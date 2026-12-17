# Sécurité : premier diagnostic des failles Oracle Database du 15 décembre 2026

*Un dossier de la série [supervision-oracle](../) : un script, une question.*

| Script | La question qu'il traite |
|---|---|
| [01-base-concernee-par-les-failles-de-decembre-2026.sql](01-base-concernee-par-les-failles-de-decembre-2026.sql) | Cette base est-elle dans les plages des **trois failles Oracle Database** du bulletin du 15 décembre 2026, quels **indicateurs d'exposition** présente-t-elle, et **que vérifier** ensuite |

---

## 01. Les failles Oracle Database du 15 décembre 2026

Le script donne un premier diagnostic, en un écran et en lecture seule. Ce n'est pas un
scanner de vulnérabilités. Il distingue trois choses :

- **Version dans la plage** : la version figure dans les versions affectées publiées par
  Oracle.
- **Exposition potentielle** : la configuration montre une voie d'accès à vérifier (port
  HTTPS de XML DB, dispatcher XDB).
- **Correction confirmée** : seul l'inventaire des correctifs du serveur
  (`opatch lsinventory`) le dit. Le script ne peut pas le confirmer.

Ce README dit ce qu'il faut faire ensuite, dans l'ordre, et d'où vient chaque affirmation.

### Ce que dit Oracle

Le 15 décembre 2026, Oracle a publié son *Critical Security Patch Update Advisory -
December 2026* (« Rev 1. Initial Release »). Trois failles visent Oracle Database Server :

| Faille | Composant | Il faut à l'attaquant | Protocole cité | CVSS 3.1 | Versions affectées |
|---|---|---|---|---|---|
| CVE-2026-127507 | XML Database | aucun privilège (« *Remote Exploit without Auth.* » : Yes) | HTTPS | **9,8** | 19.3 à 19.32, 21.3 à 21.24, 23.4.0 à 23.26.3 |
| CVE-2026-127506 | Oracle Text | `CREATE SESSION` | Oracle Net | **9,9** | 19.3 à 19.33, 21.3 à 21.24, 23.4.0 à 23.26.4 |
| CVE-2026-127508 | XML Database | `CREATE SESSION` | Oracle Net | 7,1 | 23.4.0 à 23.26.4 |

- **La faille sans compte n'est pas la mieux notée.** CVE-2026-127507 se passe de compte ;
  CVE-2026-127506 est notée 9,9, il lui suffit d'un compte qui peut se connecter, et elle
  touche aussi la 19.33.
- **Un poste qui n'a que le client Oracle n'est pas concerné** : « *None of these patches
  are applicable to client-only installations* ».
- **Les versions hors support ne sont pas testées** : « *Product releases that are not
  under Premier Support or Extended Support are not tested for the presence of
  vulnerabilities addressed by this Critical Security Patch Update. However, it is likely
  that earlier versions of affected releases are also affected* ». Le script traite donc
  une version antérieure à la 19c comme concernée (« non évaluée »).
- **Le correctif** est décrit dans le document `CPU465` de My Oracle Support.
- **L'Express Edition (XE) ne reçoit aucun correctif.** La FAQ XE d'Oracle : « *Oracle
  Database Express Edition is not supported and does not receive any patches, including
  security patches* ». Une XE dans la plage reste dans la plage : le script le signale, et
  la seule réponse est de réduire l'exposition, ou de passer sur une édition supportée
  (EE, SE2).
- **Oracle publie ses correctifs de sécurité le troisième mardi de chaque mois.** Le
  prochain, le 19 janvier 2027, est un bulletin trimestriel (CPU).

### Ce que disent les chercheurs, et pourquoi le script en tient compte

Oracle attribue le signalement de CVE-2026-127507 à Taisic Yun, de Xint, avec la Zero Day
Initiative de Trend Micro. Xint a publié son analyse le 16 décembre 2026
([xint.io](https://xint.io/blog/oracle24shell-remote-code-execution)), sous le nom
*Oracle24Shell*. Elle ne parle pas du port HTTPS, mais d'une autre voie :

- « *XDB is reached over the default TCP/1521 listener by specifying `PRESENTATION=HTTP`* » ;
- « *the listener registers FREEXDB on TCP/1521 as a connectable service without any
  additional XDB setup* » ;
- « *No database username or password is required to reach the vulnerable Authorization
  parser in XDB* ».

Sans compte, l'attaquant doit seulement atteindre le listener et connaître le nom de la
base : le service s'appelle `<nom de la base>XDB`.
La démonstration complète a été faite sur *Oracle Database Free 23.26.3.0.0*. Xint écrit que
le même défaut est présent en 21.3 (« *In 21.3 and 23.x, the same flaw was present* ») et ne
publie rien sur la 19c. Le défaut remonte, selon Xint, à la 9.2.0.1 de 2002, d'où les
« 24 ans ».
Le conseil de Xint en attendant le patch : « *restrict TCP/1521 to trusted clients and
disable or block the unused `(PRESENTATION=HTTP)` XDB path* ».

**Conséquence pour le script.** Oracle cite HTTPS ; la voie démontrée passe par le
listener. Un port HTTPS fermé ne permet donc pas de conclure qu'une base est protégée. Le
script montre les deux indicateurs, et ne dit jamais « protégée » pour une version de la
plage : seul le correctif le permet.

### Ce que le script vérifie

1. **Version** : sur toutes les versions. Avant la 19c, la version n'est pas couverte par
   le bulletin : le script la traite comme concernée et s'arrête là.
2. **Édition et dernier patch SQL** enregistré par datapatch dans ce conteneur, daté par
   rapport au 15/12/2026. Une Express Edition est signalée : elle ne reçoit aucun correctif.
3. **Version face aux plages du bulletin**, faille par faille : `DANS LA PLAGE`,
   `APRES LA PLAGE`, `23AI SEULEMENT` (faille propre à la 23ai), `AVANT LA PLAGE` ou
   `NON COUVERTE`.
4. **XML DB et Oracle Text dans ce conteneur** : statut, ports HTTP et HTTPS **configurés**.
   Configuré ne veut pas dire joignable : le script ne voit ni l'adresse d'écoute ni le
   pare-feu.
5. **Dispatcher XDB**, lu dans le paramètre `DISPATCHERS` : c'est lui qui publie le service
   `<nom de la base>XDB`. Configuré, à confirmer par `lsnrctl status`.
6. **Bilan** : la version et son nombre de failles dans la plage, l'exposition
   potentielle, et la suite à donner. C'est la dernière chose affichée avant les actions :
   en terminal, c'est elle qui reste à l'écran.

### Aperçu de la sortie

Depuis `CDB$ROOT`, sur une base 19c Enterprise Edition en 19.31, sans patch depuis le
bulletin, avec un port HTTPS de XML DB et le dispatcher XDB configurés :

```text
SQL> @01-base-concernee-par-les-failles-de-decembre-2026.sql

==========================================================================
FAILLES ORACLE DATABASE DU 15/12/2026  ==  premier diagnostic, lecture seule
==========================================================================

=== 1. VERSION ===========================================================

BASE         VERSION      LECTURE
------------ ------------ --------------------------------------------------------------------------------
ORCL         19.0.0.0.0   VERSION COUVERTE PAR LE BULLETIN

=== 2. EDITION ET DERNIER PATCH SQL (CE CONTENEUR) =======================
Un patch sans partie SQL n apparait pas ici : opatch lsinventory fait foi.

                     VERSION
CONTENEUR            COMPLETE     EDITION DERNIER PATCH SQL                                    LECTURE
-------------------- ------------ ------- ---------------------------------------------------- ---------------------------------------------
CDB$ROOT             19.31.0.0.0  EE      14/05/2026 APPLY SUCCESS Release Update 19.31.0.0    AUCUN PATCH SQL DEPUIS LE 15/12/2026

=== 3. VERSION FACE AUX PLAGES DU BULLETIN ===============================

FAILLE          CVSS COMPOSANT    REQUIS POUR L ATTAQUE       VERSION
--------------- ---- ------------ --------------------------- ---------------
CVE-2026-127507 9.8  XML DATABASE RESEAU, SANS COMPTE         DANS LA PLAGE
CVE-2026-127506 9.9  ORACLE TEXT  COMPTE AVEC CREATE SESSION  DANS LA PLAGE
CVE-2026-127508 7.1  XML DATABASE COMPTE AVEC CREATE SESSION  23AI SEULEMENT

=== 4. XML DB ET ORACLE TEXT (CE CONTENEUR) ==============================

                                              PORT   PORT
CONTENEUR            XML DB     ORACLE TEXT   HTTP  HTTPS LECTURE
-------------------- ---------- ----------- ------ ------ ------------------------------------------------------------
CDB$ROOT             VALID      VALID            0   5500 PORT HTTPS CONFIGURE

=== 5. DISPATCHER XDB (INSTANCE) =========================================

DISPATCHERS                                                  LECTURE
------------------------------------------------------------ ------------------------------------------------------------
(PROTOCOL=TCP) (SERVICE=ORCLXDB)                             DISPATCHER XDB CONFIGURE : VOIE DU LISTENER

=== BILAN (CE CONTENEUR) =================================================

RUBRIQUE               CONSTAT
---------------------- --------------------------------------------------------------------------------------------------------------
CONTENEUR              CDB$ROOT
VERSION                19.31.0.0.0 EE : DANS LA PLAGE DE 2 FAILLES SUR 3
EXPOSITION POTENTIELLE DISPATCHER XDB + PORT HTTPS 5500 CONFIGURES (A CONFIRMER : LSNRCTL STATUS)
SUITE                  VERIFIER LES CORRECTIFS INSTALLES (OPATCH LSINVENTORY) ; PATCHER S ILS MANQUENT

=== A FAIRE ==============================================================
1. Correctif : My Oracle Support, document CPU465 (EE et SE2 sous support).
2. En attendant : listener ouvert aux seuls clients de confiance ; port HTTPS et
dispatcher XDB retires s ils ne servent pas. A tester hors production (Oracle).
3. Controler : opatch lsinventory, lsnrctl status. Relancer dans chaque conteneur.
==========================================================================
```

**Comment le lire.** Le bilan suffit. La version 19.31 est dans la plage des deux failles
qui visent la 19c, et aucun patch SQL n'a été enregistré depuis le bulletin : il reste à
vérifier les correctifs installés, puis à patcher s'ils manquent. Deux indicateurs
d'exposition sont configurés : un port HTTPS de XML DB dans la racine (EM Express passe par
ce port), et le dispatcher du service `ORCLXDB`, la voie décrite par les chercheurs. Fermer
le seul port HTTPS ne suffirait pas.

### Que faire, dans l'ordre

**1. Lancer le script partout.** Dans `CDB$ROOT`, puis dans chaque PDB (une seule fois sur
une base non-CDB). Les ports de XML DB se règlent conteneur par conteneur, et la racine peut
avoir le sien. Mesuré sur la base de test : `0` dans la PDB, `5500` dans la racine.

**2. Vérifier les correctifs, puis patcher.** C'est la seule réponse complète. Le correctif
de décembre 2026 est décrit dans le document `CPU465` de My Oracle Support (accès avec un
contrat de support, pour les éditions supportées). Sur une Express Edition, il n'existe
pas : passez directement au point 3, et prévoyez une édition supportée. Attention
à un raccourci : selon les plages publiées par Oracle, une 19.33 n'est plus concernée par
CVE-2026-127507, mais l'est encore par CVE-2026-127506, notée 9,9. Ensuite, vérifier sur le
serveur avec `opatch lsinventory` (depuis `$ORACLE_HOME/OPatch`), et relancer le script :
la section 2 montre la date du dernier patch SQL.

**3. En attendant le patch, réduire l'exposition.** Ce qu'Oracle écrit : « *it may be
possible to reduce the risk of successful attack by blocking network protocols required by
an attack* », et « *Both approaches may break application functionality, so Oracle strongly
recommends that customers test changes on non-production systems* ». Concrètement :

- **N'ouvrir le listener qu'aux postes qui en ont besoin.** Par le pare-feu, ou côté Oracle
  dans le `sqlnet.ora` du listener : `TCP.VALIDNODE_CHECKING=yes` et
  `TCP.INVITED_NODES=(...)`. Piège documenté : si la liste n'inclut pas le serveur lui-même,
  `lsnrctl` ne peut plus administrer le listener.
- **Fermer le port HTTPS de XML DB s'il ne sert pas.** Dans le conteneur où la section 4
  l'affiche : `EXEC DBMS_XDB_CONFIG.SETHTTPSPORT(0)`. Notez la valeur avant pour revenir en
  arrière. EM Express passe par ce port : il cessera d'y répondre.
- **Couper le service XDB du listener s'il ne sert pas**, comme le recommandent les
  chercheurs. Il vient du paramètre `DISPATCHERS`, réglé ainsi par défaut. C'est un geste
  de DBA : ce paramètre configure les dispatchers du serveur partagé, et le guide de mise à
  niveau en fait le premier point de la configuration du port d'EM Express. Le modifier peut
  donc couper l'accès HTTP à XML DB et EM Express. À vérifier d'abord : aucune application
  ne doit s'en servir.
- **Ne cherchez pas à désinstaller XML DB** : « *Starting with Oracle Database 12c, Oracle
  XML DB is a mandatory component of Oracle Database. You cannot uninstall Oracle XML DB* ».
- **Pour CVE-2026-127506**, Oracle indique que retirer des privilèges aux comptes qui n'en
  ont pas besoin peut réduire le risque, sans dire lesquels. Le bulletin ne le précisant
  pas, ce README ne le devine pas : patch, et revue des comptes ouverts qui ne servent plus.

**4. Versions antérieures à la 19c (11g, 12c, 18c).** Le bulletin ne les couvre pas : pas
de correctif, et Oracle ne les teste pas. Le script ne s'y exécute qu'en section 1.
Restreindre l'accès au listener est le seul levier immédiat, et la mise à niveau la seule
sortie.

**5. Confirmer sur le serveur.** `lsnrctl status` liste les services : un service qui se
termine par `XDB` signale la voie décrite par les chercheurs. Les ports de XML DB y
apparaissent aussi. Sur la base de test, le port HTTPS s'affiche ainsi :
`(DESCRIPTION=(ADDRESS=(PROTOCOL=tcps)(HOST=127.0.0.1)(PORT=5500))...(Presentation=HTTP)(Session=RAW))`.
`HOST=127.0.0.1` veut dire que le port n'écoute que sur le serveur lui-même ; un nom de
machine ou une adresse réseau veut dire qu'il écoute sur le réseau.

### Ce que le script ne fait pas

- **Il ne dit pas si le correctif est déjà appliqué.** La version ne le dit pas, et la vue
  des patchs SQL ne contient que les patchs qui comportent des scripts SQL. La preuve est
  `opatch lsinventory`.
- **Il ne teste pas si un port est joignable** depuis le réseau : c'est le pare-feu qui
  décide.
- **Il ne tente rien contre la base** : aucune connexion au service XDB, aucune exploitation.
- **Il ne couvre que la base de données.** Le bulletin vise aussi d'autres produits Oracle.

### Portée et limites

- **Écrit pour 19c et plus** (colonnes `VERSION_FULL` et `EDITION`), les versions que
  couvre le bulletin. Avant la 19c, la section 1 donne la réponse ; les suivantes rendent
  `ORA-00904` ou `ORA-00942`, c'est attendu.
- **Exécuté sur 21c Express Edition 21.3.0.0.0**, multitenant : dans la PDB et dans
  `CDB$ROOT` en SYSDBA, puis dans la PDB avec un compte qui n'a que les droits ci-dessous
  (même sortie qu'en SYSDBA). Un port HTTPS a été ouvert puis refermé dans la PDB de test
  pour vérifier les deux lectures. Le calcul des plages et celui du bilan ont été vérifiés à
  part sur des versions simulées, bornes comprises (19.32 et 19.33, 21.24 et 21.25, 23.26.3
  et 23.26.4), et la détection du dispatcher XDB sur sept valeurs de `DISPATCHERS`. La base
  de test étant une XE, la lecture pour une édition supportée (« vérifier les correctifs »)
  a été vérifiée en exécutant la requête du bilan avec une version et une édition
  simulées. **Pas encore exécuté sur 19c ni sur 23ai, ni sur une édition EE ou SE2.**
- **Un conteneur à la fois** pour les ports de XML DB ; `DISPATCHERS` vaut pour toute
  l'instance.
- **La détection du dispatcher XDB** cherche un `SERVICE=` dont le nom se termine par `XDB`
  dans `DISPATCHERS`, le format par défaut. Un dispatcher configuré autrement peut lui
  échapper, et un dispatcher configuré n'est pas forcément publié : `lsnrctl status` fait
  foi.
- **Sans le droit sur `V$PARAMETER`**, la section 5 et le bilan rendent `ORA-00942` : visible,
  jamais silencieux.
- **RAC : hors périmètre.** La version lue est celle de l'instance courante, et le script
  le signale en section 2.

### Vérifier que le script détecte

Sur une base de test uniquement, dans une PDB de test :

```sql
ALTER SESSION SET CONTAINER = <votre_pdb_de_test>;
SELECT DBMS_XDB_CONFIG.GETHTTPSPORT FROM dual;   -- notez la valeur
EXEC DBMS_XDB_CONFIG.SETHTTPSPORT(5501)
```

Relancez le script dans cette PDB : la section 4 affiche `PORT HTTPS CONFIGURE`, et le
bilan ajoute `PORT HTTPS 5501` à l'exposition potentielle. Remise en
état : `EXEC DBMS_XDB_CONFIG.SETHTTPSPORT(<valeur notée>)`.

### Droits requis

```sql
GRANT CREATE SESSION TO lecteur;
GRANT SELECT ON sys.v_$instance         TO lecteur;
GRANT SELECT ON sys.v_$database         TO lecteur;
GRANT SELECT ON sys.v_$parameter        TO lecteur;
GRANT SELECT ON sys.dba_registry        TO lecteur;
GRANT SELECT ON sys.dba_registry_sqlpatch TO lecteur;
```

Ou `SELECT_CATALOG_ROLE`. `DBMS_XDB_CONFIG` est exécutable par `PUBLIC` (« *The EXECUTE
privilege is granted to PUBLIC* ») : mesuré, un compte sans droit particulier lit la vraie
valeur des ports.

### Sources

- Oracle, *Critical Security Patch Update Advisory - December 2026*, Rev 1 du 15/12/2026 :
  [oracle.com/security-alerts/cspudec2026.html](https://www.oracle.com/security-alerts/cspudec2026.html)
  (matrice *Oracle Database Server*, *Workarounds*, *Credit Statement*, versions supportées,
  calendrier). Fiche NVD : [CVE-2026-127507](https://nvd.nist.gov/vuln/detail/CVE-2026-127507).
- Xint, *Oracle24Shell: A 24-Year-Old Pre-Authentication RCE in Oracle Database's Default
  Configuration*, 16/12/2026 :
  [xint.io/blog/oracle24shell-remote-code-execution](https://xint.io/blog/oracle24shell-remote-code-execution).
- *Oracle Database 19c Reference* : `DISPATCHERS` p. 1-108 ; `DBA_REGISTRY` p. 5-187 ;
  `DBA_REGISTRY_SQLPATCH` p. 5-190 et 5-191 (« *A SQL patch is a patch that contains SQL
  scripts which need to be run after OPatch completes* ») ; `V$DATABASE` (`CDB`) p. 7-170 ;
  `V$INSTANCE` (`VERSION_FULL`, `PARALLEL`) p. 8-9, (`EDITION`, dont `XE`) p. 8-11.
- Oracle, *Oracle Database Express Edition FAQ* (pas de correctif pour XE, y compris de
  sécurité ; correctifs réservés aux éditions supportées comme EE et SE2) :
  [oracle.com/database/technologies/appdev/xe/faq.html](https://www.oracle.com/database/technologies/appdev/xe/faq.html).
- *Oracle Database 19c PL/SQL Packages and Types Reference*, `DBMS_XDB_CONFIG` :
  modèle de sécurité p. 189-1, `GETHTTPPORT` p. 189-11, `GETHTTPSPORT` p. 189-12,
  `SETGLOBALPORTENABLED` (port de la racine qui sert les PDB) p. 189-13 et 189-14,
  `SETHTTPSPORT` p. 189-15.
- *Oracle Database 19c Upgrade Guide* : XML DB obligatoire p. 10-66 ; EM Express, ports
  XML DB et `DISPATCHERS` par défaut p. 10-82 ; port EM Express proposé par DBCA p. B-15.
- *Oracle Database 19c Installation Guide for Linux* : `opatch lsinventory` p. 12-16 ; ports
  par défaut de XML DB p. E-2. *Installation Guide for Microsoft Windows* : p. 7-26.
- *Oracle Database 19c Net Services Reference* : `TCP.INVITED_NODES` p. 5-52,
  `TCP.VALIDNODE_CHECKING` p. 5-53. *Net Services Administrator's Guide* : p. 12-5.
- *Oracle Database 19c SQL Language Reference* : `SYS_CONTEXT('USERENV', 'CON_NAME')`
  p. 7-349.

---

Nouveaux scripts régulièrement. Pour être prévenu,
**[suivez-moi sur LinkedIn](https://www.linkedin.com/in/omar-sall)**.

Je construis **Deynao**, la supervision continue des parcs Oracle on-premise : en lecture
seule, sans agent sur les serveurs de bases, aucun flux transmis à l'éditeur. En phase
d'évaluation, sur vos propres bases : [deynao.fr](https://deynao.fr)
