# Oma WordPress-palvelin VirtualBoxiin

Tämän ohjeen avulla rakennat omalle koneellesi **Debian 13 -virtuaalipalvelimen**, jossa on valmiiksi asennettu **WordPress**. Ohje toimii Windowsissa, macOS:ssä ja Linuxissa.

**Lopputulos:** VirtualBoxissa pyörii Debian-palvelin, jossa on Apache, MariaDB, PHP ja suomenkielinen WordPress. Avaat sivuston oman koneesi selaimessa osoitteessa <http://localhost:8080>.

Ohje on tehty ammatillisen koulutuksen kurssille *Verkkopalvelun tekninen toteuttaminen* (Tieto- ja viestintätekniikan perustutkinto), mutta sitä voi käyttää kuka tahansa.

```
Oma kone                         VirtualBox: Debian 13 (wp-palvelin)
┌──────────────────┐             ┌──────────────────────────────────┐
│ selain           │ :8080 ───►  │ :80  Apache + PHP → WordPress    │
│ pääte (ssh)      │ :2222 ───►  │ :22  SSH                         │
└──────────────────┘             │      MariaDB (tietokanta)        │
                                 └──────────────────────────────────┘
```

---

## 1. Lataa ohjelmat

1. **VirtualBox:** <https://www.virtualbox.org/wiki/Downloads>. Asenna oman käyttöjärjestelmäsi versio.
2. **Debian 13 netinst** -asennuslevy: <https://www.debian.org/distrib/netinst>
   - Windows, Linux ja Intel-Mac: **amd64**
   - Mac, jossa on Apple M -suoritin (M1, M2, M3…): **arm64**

## 2. Luo virtuaalikone

VirtualBoxissa valitse **Uusi** (New):

| Asetus | Arvo |
|---|---|
| Nimi | `wp-palvelin` |
| ISO-levykuva | lataamasi Debian-tiedosto |
| **Ohita automaattinen asennus** (Skip Unattended Installation) | ✔ ruksaa tämä |
| Muisti | 2048 MB |
| Suorittimet | 2 |
| Levy | 20 GB |

## 3. Tee porttiohjaukset

Valitse kone → **Asetukset → Verkko → Sovitin 1** (NAT) → **Lisäasetukset → Porttiohjaus**. Lisää kaksi sääntöä:

| Nimi | Protokolla | Isäntäportti | Vieraan portti |
|---|---|---|---|
| ssh | TCP | 2222 | 22 |
| http | TCP | 8080 | 80 |

## 4. Asenna Debian

Käynnistä kone ja valitse **Install** (tekstitilainen asennus):

1. Kieli **suomi**, sijainti **Suomi**, näppäimistö **suomi**
2. Konenimi `wp-palvelin`, verkkoaluetta ei tarvita
3. **Pääkäyttäjän (root) salasana: jätä TYHJÄKSI.** Silloin oma käyttäjätunnuksesi saa `sudo`-oikeudet.
4. Luo oma käyttäjä ja salasana, ja kirjoita salasana muistiin
5. Osiointi: **Ohjattu – käytä koko levyä**, kaikki tiedostot yhdellä osiolla
6. Peilipalvelin: Suomi → `deb.debian.org`
7. **Ohjelmistovalinta:** poista ruksit kohdista *Debianin työpöytäympäristö* ja *GNOME*. Ruksaa **SSH-palvelin** ja **tavalliset järjestelmätyökalut**.
8. GRUB asennetaan ensimmäiselle levylle

Käynnistä uudelleen ja kirjaudu sisään. Sammuta kone (`sudo poweroff`) ja ota VirtualBoxissa **tilannevedos** nimeltä `puhdas-asennus`.

## 5. Asenna WordPress skriptillä

Käynnistä virtuaalikone. Avaa omalla koneellasi pääte (Windowsissa **PowerShell**, Macissa ja Linuxissa **Pääte/Terminal**) ja ota SSH-yhteys:

```bash
ssh -p 2222 omatunnus@localhost
```

Hae skripti virtuaalikoneeseen:

```bash
wget https://raw.githubusercontent.com/SalakariK/verkkopalvelu-kurssi/main/asenna-wordpress.sh
```

**Lue skripti ennen kuin ajat sen.** Älä koskaan aja internetistä ladattua skriptiä pääkäyttäjänä lukematta sitä:

```bash
less asenna-wordpress.sh
```

Aja skripti:

```bash
sudo bash asenna-wordpress.sh
```

Skripti kysyy sivuston osoitteen, nimen sekä ylläpitäjän tunnuksen ja sähköpostin. Paina **Enter**, jos oletus käy. Asennus kestää 5–15 minuuttia. Lopuksi skripti näyttää ylläpitäjän tunnuksen ja salasanan ja tallentaa ne tiedostoon:

```bash
sudo cat /root/wordpress-tunnukset.txt
```

## 6. Avaa WordPress

Avaa oman koneesi selaimessa:

- sivusto: <http://localhost:8080>
- hallintapaneeli: <http://localhost:8080/wp-admin>

Kirjaudu sisään ja **vaihda salasana** omaksesi (Käyttäjät → Profiili). Ota lopuksi tilannevedos `wordpress-asennettu`.

---

## Mitä skripti tekee?

| Vaihe | Mitä tapahtuu |
|---|---|
| 1 | Päivittää järjestelmän |
| 2 | Asentaa Apachen, MariaDB:n ja PHP:n |
| 3 | Koventaa MariaDB:n ja luo WordPressille oman tietokannan ja käyttäjän (satunnainen salasana) |
| 4 | Säätää PHP:n latausrajat ja piilottaa versiotiedot |
| 5 | Asentaa WP-CLI:n ja tarkistaa sen tarkistussumman |
| 6 | Asettaa Apacheen WordPress-sivuston ja selkeät osoitteet |
| 7 | Asentaa suomenkielisen WordPressin: satunnainen ylläpitäjän salasana, Suomen aika-asetukset, teemaeditori pois käytöstä ja hakukoneiden indeksointi estetty |
| 8 | Ottaa palomuurin (ufw) käyttöön ja sallii vain portit 22 ja 80 |

Asetukset voi antaa myös ympäristömuuttujina, jolloin skripti ei kysy niitä:

```bash
sudo SIVUSTON_OSOITE=http://localhost:8080 ADMIN_TUNNUS=opiskelija bash asenna-wordpress.sh
```

Tuetut järjestelmät: Debian 12–13 ja Ubuntu 22.04 tai uudempi.

## Ongelmatilanteet

| Ongelma | Ratkaisu |
|---|---|
| *VT-x/AMD-V is disabled* | Ota virtualisointi käyttöön koneen BIOS/UEFI-asetuksista (Intel VT-x tai AMD SVM). |
| Windowsissa kone on hidas tai näkyy kilpikonnakuvake | Hyper-V tai WSL on käytössä. Toimii hitaammin, mutta riittää harjoitteluun. |
| Mac M -suorittimella asennus ei käynnisty | Lataa **arm64**-levykuva, ei amd64. |
| `sudo: command not found` tai *ei ole sudoers-tiedostossa* | Annoit asennuksessa root-salasanan. Kirjaudu rootina (`su -`) ja aja `apt install sudo && usermod -aG sudo omatunnus`. Kirjaudu ulos ja takaisin. |
| `ssh: connect to host localhost port 2222: Connection refused` | Tarkista porttiohjaus ja että SSH-palvelin on asennettu (`sudo apt install openssh-server`). |
| Selaimessa näkyy väärä sivu (esim. *Welcome to nginx!*) tai `localhost:8080` ei aukea | Jokin muu oman koneen ohjelma käyttää porttia 8080. Vaihda VirtualBoxissa isäntäportiksi esim. **8082** (älä käytä 8081:tä, se on varattu osan 7 tuotantokoneelle). Jos WordPress on jo asennettu, vaihda osoite virtuaalikoneessa: `sudo -u www-data wp --path=/var/www/wordpress search-replace 'http://localhost:8080' 'http://localhost:8082' --skip-columns=guid`. Käytä sen jälkeen osoitetta `localhost:8082` kaikissa tehtävissä. |
| Sivu ei aukea, vaikka portti on vapaa | Tarkista porttiohjauksen **vieraan portti**: sen pitää olla **80** (http) ja 22 (ssh). Kirjoitusvirhe, esim. 50, estää yhteyden. |
| Selain ohjaa sinut osoitteeseen `localhost:8080`, vaikka käytät toista porttia | WordPress muistaa asennuksessa annetun osoitteen. Vaihda se yllä olevalla `search-replace`-komennolla. |
| Skripti keskeytyy | Katso loki: `sudo tail -50 /var/log/asenna-wordpress.log`. Palaa tilannevedokseen `puhdas-asennus` ja yritä uudelleen. |

## Huomio

Palvelin on tarkoitettu **harjoitteluun omalla koneella**. Älä avaa sitä sellaisenaan internetiin: siinä ei ole HTTPS:ää, eikä automaattisia päivityksiä ole otettu käyttöön.
