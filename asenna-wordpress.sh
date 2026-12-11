#!/usr/bin/env bash
# =============================================================================
# asenna-wordpress.sh
# Kurssi: Verkkopalvelun tekninen toteuttaminen
#
# Pystyttää tyhjälle Debian- tai Ubuntu-palvelimelle LAMP-ympäristön
# (Linux, Apache, MariaDB, PHP) ja asentaa suomenkielisen WordPressin.
#
# Käyttö:   sudo bash asenna-wordpress.sh
#
# Asetukset voi antaa myös ympäristömuuttujina, jolloin skripti ei kysy niitä:
#   sudo SIVUSTON_OSOITE=http://localhost:8080 ADMIN_TUNNUS=opiskelija \
#        bash asenna-wordpress.sh
#
# Tuetut järjestelmät: Debian 12–13, Ubuntu 22.04 ja uudemmat.
# =============================================================================

set -Eeuo pipefail

# --- Vakiot ------------------------------------------------------------------
WP_HAKEMISTO=/var/www/wordpress
TUNNUSTIEDOSTO=/root/wordpress-tunnukset.txt
LOKI=/var/log/asenna-wordpress.log
WPCLI=/usr/local/bin/wp
DB_NIMI=wordpress
DB_KAYTTAJA=wpkayttaja

# --- Apufunktiot -------------------------------------------------------------
info()    { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
ok()      { printf '    \033[1;32m✔\033[0m %s\n' "$*"; }
varoitus(){ printf '    \033[1;33m! %s\033[0m\n' "$*"; }
virhe()   { printf '\n\033[1;31mVIRHE: %s\033[0m\n' "$*" >&2; exit 1; }

trap 'virhe "Asennus keskeytyi rivillä $LINENO. Katso loki: sudo tail -50 $LOKI"' ERR

# Kysyy arvon käyttäjältä. Enter hyväksyy oletuksen.
kysy() {
    local kysymys=$1 oletus=$2 vastaus=""
    if [[ -t 0 ]]; then
        read -rp "    $kysymys [$oletus]: " vastaus
    fi
    printf '%s' "${vastaus:-$oletus}"
}

# Satunnainen salasana (vain kirjaimia ja numeroita, n. 40 merkkiä).
salasana() { openssl rand -base64 33 | tr -dc 'A-Za-z0-9'; }

# WP-CLI ajetaan www-palvelimen käyttäjänä (www-data), ei rootina.
wpcli() {
    runuser -u www-data -- env HOME=/tmp WP_CLI_CACHE_DIR=/tmp/wp-cli-cache \
        "$WPCLI" --path="$WP_HAKEMISTO" "$@"
}

# Ohjelmien asennus ilman kysymyksiä. Tulosteet menevät lokiin.
apt_asenna() {
    apt-get install -y -q \
        -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold \
        "$@" >>"$LOKI" 2>&1
}

# --- 0. Tarkistukset ---------------------------------------------------------
[[ $EUID -eq 0 ]] || virhe "Aja skripti pääkäyttäjän oikeuksin: sudo bash $0"

# shellcheck source=/dev/null
. /etc/os-release
case "${ID:-}" in
    debian|ubuntu) ;;
    *) virhe "Skripti on tehty Debianille ja Ubuntulle. Tämä järjestelmä on: ${PRETTY_NAME:-tuntematon}" ;;
esac

if [[ -e $WP_HAKEMISTO/wp-config.php ]]; then
    virhe "WordPress on jo asennettu hakemistoon $WP_HAKEMISTO. Palaa tarvittaessa tilannevedokseen 'puhdas-asennus'."
fi

: >"$LOKI"
chmod 600 "$LOKI"

cat <<'TERVETULOA'

  ┌────────────────────────────────────────────────────────┐
  │  WordPress-palvelimen asennus                          │
  │  Verkkopalvelun tekninen toteuttaminen                 │
  └────────────────────────────────────────────────────────┘

  Vastaa kysymyksiin tai paina Enter, niin oletus kelpaa.

TERVETULOA

SIVUSTON_OSOITE=${SIVUSTON_OSOITE:-$(kysy "Sivuston osoite" "http://localhost:8080")}
SIVUSTON_NIMI=${SIVUSTON_NIMI:-$(kysy "Sivuston nimi" "Harjoitussivusto")}
ADMIN_TUNNUS=${ADMIN_TUNNUS:-$(kysy "WordPressin ylläpitäjän tunnus" "yllapitaja")}
ADMIN_EMAIL=${ADMIN_EMAIL:-$(kysy "Ylläpitäjän sähköposti" "yllapitaja@example.com")}

SIVUSTON_OSOITE=${SIVUSTON_OSOITE%/}   # poistetaan mahdollinen loppukauttaviiva
[[ $SIVUSTON_OSOITE =~ ^https?:// ]] || virhe "Osoitteen pitää alkaa http:// tai https://"
[[ $ADMIN_TUNNUS =~ ^[A-Za-z0-9._-]{3,}$ ]] || virhe "Tunnuksessa saa olla vain kirjaimia a–z, numeroita ja merkit . _ - (vähintään 3 merkkiä)."
[[ ${ADMIN_TUNNUS,,} != admin ]] || virhe "Älä käytä tunnusta 'admin': hyökkääjät kokeilevat sitä ensimmäisenä."

echo
echo "  Asennus alkaa. Se kestää 5–15 minuuttia. Tarkempi loki: $LOKI"

# --- 1. Järjestelmän päivitys ja ohjelmat ------------------------------------
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a   # Ubuntu: älä kysy palveluiden uudelleenkäynnistyksestä

info "1/8 Päivitetään järjestelmä"
apt-get update -q >>"$LOKI" 2>&1
apt-get upgrade -y -q \
    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold >>"$LOKI" 2>&1
ok "Järjestelmä päivitetty"

info "2/8 Asennetaan Apache, MariaDB ja PHP"
apt_asenna \
    apache2 \
    mariadb-server \
    php php-cli libapache2-mod-php \
    php-mysql php-curl php-gd php-intl php-mbstring php-xml php-zip php-bcmath \
    curl openssl unzip ca-certificates less ufw
ok "LAMP-paketit asennettu"

# Valinnainen: parempi kuvankäsittely. Asennus ei kaadu, jos pakettia ei ole.
if apt_asenna php-imagick; then
    ok "php-imagick asennettu"
else
    varoitus "php-imagick ei asentunut (ei haittaa, WordPress käyttää GD:tä)"
fi

systemctl enable --now apache2 mariadb >>"$LOKI" 2>&1
ok "Apache ja MariaDB käynnissä"

# --- 2. MariaDB --------------------------------------------------------------
info "3/8 Tietokanta"

# Sama kuin mysql_secure_installation: poistetaan anonyymit käyttäjät,
# rootin etäkirjautuminen ja test-tietokanta. Root kirjautuu vain
# paikallisesti käyttöjärjestelmän root-tunnuksella (unix_socket).
mariadb <<'SQL'
DELETE FROM mysql.global_priv WHERE User='';
DELETE FROM mysql.global_priv WHERE User='root' AND Host NOT IN ('localhost','127.0.0.1','::1');
DROP DATABASE IF EXISTS test;
DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%';
FLUSH PRIVILEGES;
SQL
ok "MariaDB koventettu"

# WordPress saa oman tietokannan ja käyttäjän, jolla on oikeudet vain siihen.
DB_SALASANA=$(salasana)
mariadb <<SQL
CREATE DATABASE IF NOT EXISTS \`$DB_NIMI\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$DB_KAYTTAJA'@'localhost' IDENTIFIED BY '$DB_SALASANA';
ALTER USER '$DB_KAYTTAJA'@'localhost' IDENTIFIED BY '$DB_SALASANA';
GRANT ALL PRIVILEGES ON \`$DB_NIMI\`.* TO '$DB_KAYTTAJA'@'localhost';
FLUSH PRIVILEGES;
SQL
ok "Tietokanta '$DB_NIMI' ja käyttäjä '$DB_KAYTTAJA' luotu"

# --- 3. PHP ------------------------------------------------------------------
info "4/8 PHP-asetukset"
PHP_VERSIO=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
PHP_CONF=/etc/php/$PHP_VERSIO/apache2/conf.d
[[ -d $PHP_CONF ]] || virhe "PHP:n asetushakemistoa $PHP_CONF ei löydy."

cat >"$PHP_CONF/99-wordpress.ini" <<'INI'
; Kurssin WordPress-asetukset
upload_max_filesize = 64M
post_max_size = 64M
memory_limit = 256M
max_execution_time = 120
; Älä kerro PHP:n versiota HTTP-otsakkeissa
expose_php = Off
INI
ok "PHP $PHP_VERSIO: latausraja 64 Mt, muistiraja 256 Mt"

# --- 4. WP-CLI ---------------------------------------------------------------
info "5/8 WP-CLI (WordPressin komentorivityökalu)"
WPCLI_URL=https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
TMP_PHAR=$(mktemp)
curl -fsSL -o "$TMP_PHAR" "$WPCLI_URL"
ODOTETTU=$(curl -fsSL "$WPCLI_URL.sha512" | tr -d '[:space:]' | cut -c1-128)
SAATU=$(sha512sum "$TMP_PHAR" | cut -d' ' -f1)
[[ $ODOTETTU == "$SAATU" ]] || virhe "WP-CLI:n tarkistussumma ei täsmää. Lataus on voinut vioittua."
install -m 755 "$TMP_PHAR" "$WPCLI"
rm -f "$TMP_PHAR"
ok "WP-CLI asennettu ja tarkistussumma tarkistettu"

# --- 5. Apache ---------------------------------------------------------------
info "6/8 Apache-asetukset"
mkdir -p "$WP_HAKEMISTO"
chown www-data:www-data "$WP_HAKEMISTO"

cat >/etc/apache2/sites-available/wordpress.conf <<EOF
<VirtualHost *:80>
    ServerAdmin $ADMIN_EMAIL
    DocumentRoot $WP_HAKEMISTO

    <Directory $WP_HAKEMISTO>
        Options FollowSymLinks
        AllowOverride All
        Require all granted
    </Directory>

    ErrorLog \${APACHE_LOG_DIR}/wordpress-error.log
    CustomLog \${APACHE_LOG_DIR}/wordpress-access.log combined
</VirtualHost>
EOF

# Älä kerro Apachen versiota virhesivuilla ja otsakkeissa.
sed -i -e 's/^ServerTokens .*/ServerTokens Prod/' \
       -e 's/^ServerSignature .*/ServerSignature Off/' \
       /etc/apache2/conf-available/security.conf

a2enmod -q rewrite headers >>"$LOKI" 2>&1
a2dissite -q 000-default >>"$LOKI" 2>&1 || true
a2ensite -q wordpress >>"$LOKI" 2>&1
apache2ctl configtest >>"$LOKI" 2>&1 || virhe "Apachen asetuksissa on virhe."
systemctl restart apache2
ok "Sivusto 'wordpress' käytössä, oletussivu poistettu käytöstä"

# --- 6. WordPress ------------------------------------------------------------
info "7/8 WordPress"
ADMIN_SALASANA=$(salasana)

wpcli core download --locale=fi >>"$LOKI" 2>&1
ok "WordPress ladattu (suomi)"

wpcli config create \
    --dbname="$DB_NIMI" --dbuser="$DB_KAYTTAJA" --dbpass="$DB_SALASANA" \
    --dbhost=localhost --dbcharset=utf8mb4 --locale=fi >>"$LOKI" 2>&1
# Päivitykset ja lisäosat asennetaan suoraan selaimesta ilman FTP-kysymystä.
wpcli config set FS_METHOD direct >>"$LOKI" 2>&1
# Estää teema- ja lisäosaeditorin hallintapaneelissa (tietoturva).
wpcli config set DISALLOW_FILE_EDIT true --raw >>"$LOKI" 2>&1
ok "wp-config.php luotu"

wpcli core install \
    --url="$SIVUSTON_OSOITE" \
    --title="$SIVUSTON_NIMI" \
    --admin_user="$ADMIN_TUNNUS" \
    --admin_password="$ADMIN_SALASANA" \
    --admin_email="$ADMIN_EMAIL" \
    --skip-email >>"$LOKI" 2>&1
ok "WordPress asennettu"

# Suomalaiset asetukset
wpcli option update timezone_string 'Europe/Helsinki' >>"$LOKI" 2>&1
wpcli option update date_format 'j.n.Y'               >>"$LOKI" 2>&1
wpcli option update time_format 'H:i'                 >>"$LOKI" 2>&1
wpcli option update start_of_week 1                   >>"$LOKI" 2>&1
# Harjoitussivusto: pyydetään hakukoneita olemaan indeksoimatta.
wpcli option update blog_public 0                     >>"$LOKI" 2>&1
# Selkeät osoitteet: /sivun-nimi/ eikä /?p=123
wpcli rewrite structure '/%postname%/'                >>"$LOKI" 2>&1

# Poistetaan turhat esimerkkilisäosat.
wpcli plugin delete hello akismet >>"$LOKI" 2>&1 || true
# Teemojen ja lisäosien suomennokset (install asentaa, update päivittää)
wpcli language theme install --all fi  >>"$LOKI" 2>&1 || true
wpcli language plugin install --all fi >>"$LOKI" 2>&1 || true
wpcli language theme update --all      >>"$LOKI" 2>&1 || true
wpcli language plugin update --all     >>"$LOKI" 2>&1 || true

# .htaccess selkeitä osoitteita varten (WP-CLI ei osaa kirjoittaa sitä itse).
cat >"$WP_HAKEMISTO/.htaccess" <<'HTACCESS'
# BEGIN WordPress
<IfModule mod_rewrite.c>
RewriteEngine On
RewriteRule .* - [E=HTTP_AUTHORIZATION:%{HTTP:Authorization}]
RewriteBase /
RewriteRule ^index\.php$ - [L]
RewriteCond %{REQUEST_FILENAME} !-f
RewriteCond %{REQUEST_FILENAME} !-d
RewriteRule . /index.php [L]
</IfModule>
# END WordPress
HTACCESS

# Oikeudet: kaikki www-datan omistukseen, hakemistot 755, tiedostot 644,
# wp-config.php (sisältää tietokannan salasanan) vain 640.
chown -R www-data:www-data "$WP_HAKEMISTO"
find "$WP_HAKEMISTO" -type d -exec chmod 755 {} +
find "$WP_HAKEMISTO" -type f -exec chmod 644 {} +
chmod 640 "$WP_HAKEMISTO/wp-config.php"
ok "Suomalaiset asetukset, selkeät osoitteet ja tiedosto-oikeudet"

# --- 7. Palomuuri ------------------------------------------------------------
info "8/8 Palomuuri (ufw)"
ufw allow 22/tcp comment 'SSH' >>"$LOKI" 2>&1
ufw allow 80/tcp comment 'HTTP' >>"$LOKI" 2>&1
ufw --force enable >>"$LOKI" 2>&1
ok "Sallittu vain portit 22 (SSH) ja 80 (HTTP)"

# --- Valmis ------------------------------------------------------------------
(
    umask 077
    cat >"$TUNNUSTIEDOSTO" <<EOF
WordPress-palvelimen tunnukset (luotu $(date '+%-d.%-m.%Y %H:%M'))
==================================================================

Sivusto:          $SIVUSTON_OSOITE
Hallintapaneeli:  $SIVUSTON_OSOITE/wp-admin

WordPress-ylläpitäjä
  tunnus:         $ADMIN_TUNNUS
  salasana:       $ADMIN_SALASANA
  sähköposti:     $ADMIN_EMAIL

Tietokanta (WordPress käyttää näitä, tiedosto wp-config.php)
  tietokanta:     $DB_NIMI
  käyttäjä:       $DB_KAYTTAJA
  salasana:       $DB_SALASANA

WordPressin tiedostot:  $WP_HAKEMISTO
Apachen lokit:          /var/log/apache2/wordpress-*.log
Asennusloki:            $LOKI
EOF
)

trap - ERR

cat <<EOF

  ┌────────────────────────────────────────────────────────┐
  │  Valmis! WordPress on asennettu.                       │
  └────────────────────────────────────────────────────────┘

  Sivusto:          $SIVUSTON_OSOITE
  Hallintapaneeli:  $SIVUSTON_OSOITE/wp-admin

  Tunnus:           $ADMIN_TUNNUS
  Salasana:         $ADMIN_SALASANA

  Tunnukset on tallennettu tiedostoon $TUNNUSTIEDOSTO
  Näet ne myöhemmin komennolla:  sudo cat $TUNNUSTIEDOSTO

  Seuraavaksi:
   1. Avaa hallintapaneeli selaimessa ja kirjaudu sisään.
   2. Vaihda salasana omaksesi: Käyttäjät → Profiili.
   3. Ota VirtualBoxissa tilannevedos 'wordpress-asennettu'.

EOF
