# Jobs : ceux qui échouent en silence

*Un dossier de la série [supervision-oracle](../) : un script, une question.*

| Script | La question qu'il traite |
|---|---|
| [01-jobs-qui-echouent-en-silence.sql](01-jobs-qui-echouent-en-silence.sql) | Quels jobs du planificateur **ne s'exécutent plus**, et lesquels **échouent à chaque passage** sans que leur état ne change |

---

## 01. Les jobs qui échouent en silence

Un job planifié peut cesser de faire son travail de deux façons, et aucune des deux ne fait
de bruit. `01-jobs-qui-echouent-en-silence.sql` cherche les deux.

### Pourquoi ça compte

**Un job `BROKEN` ne s'exécute plus.** La documentation de `DBMS_SCHEDULER` le dit pour
l'attribut `max_failures` : « *Once a job is disabled, it is no longer executed and its
STATE is set to BROKEN* ». Rien ne le relance. Il faut corriger la cause, puis le
réactiver, ce qui remet son compteur d'échecs à zéro.

**Un job créé avec les valeurs par défaut ne devient jamais `BROKEN`.** `MAX_FAILURES` est
vide par défaut, et la documentation dit ce que cela veut dire : « *new instances of the job
are started regardless of how many previous instances have failed* ». Une purge qui échoue
toutes les nuits continue d'être lancée toutes les nuits.

**Et son état ne le montre pas.** C'est mesuré, pas supposé : sur la base de test, trois
jobs qui lèvent une erreur à chaque exécution, relevés après deux passages.

| Job de test | Comportement | État relevé |
|---|---|---|
| se répète chaque minute, sans limite d'échecs | relancé à chaque minute | `SCHEDULED` |
| se répète chaque minute, `max_failures` à 2 | désactivé au deuxième échec | `BROKEN` |
| exécution unique | une seule tentative | `FAILED` |

L'état `FAILED` n'est apparu que pour le job à exécution unique. Un contrôle qui ne compte
que les jobs `FAILED` et `BROKEN` ne voit donc pas la purge qui échoue toutes les nuits. Le
script lit aussi le **dernier passage** de chaque job dans l'historique d'exécution.

### Ce que le script vérifie

1. **Le conteneur.** Les vues des jobs ne montrent que le conteneur courant : le script
   l'affiche, et prévient que depuis `CDB$ROOT` les jobs des PDB ne sont pas visibles.
2. **Le bilan**, selon les règles d'une supervision continue. Critique : au moins un job
   `BROKEN`, plus de 30 % des jobs en `FAILED`, aucun job activé, ou trois jobs en retard et
   plus. Attention : un job en `FAILED`, un job en retard, ou des jobs activés dont aucun
   n'est planifié. En retard veut dire activé, pas en cours d'exécution, et prochaine
   exécution dépassée. Une dernière colonne compte ce que ces règles ne regardent pas : les
   jobs activés dont le dernier passage a échoué sans que leur état change. Sans eux, s'il reste des
   jobs qui ont déjà échoué, la lecture le dit aussi (`ONT DEJA ECHOUE`) au lieu d'un `OK`.
3. **Les jobs à regarder** : `BROKEN`, `FAILED`, en retard, en échec à leur dernier passage,
   ou qui ont déjà échoué. Pour chacun : son état, son nombre d'échecs (`FAILURE_COUNT`), sa
   limite d'échecs (`MAX_FAILURES`, `AUCUNE` quand elle est vide), le statut du dernier
   passage (`EN COURS` pendant un passage, `(absent)` s'il manque à l'historique), et une
   lecture.
4. **La dernière erreur et les horaires** des mêmes jobs : dernier début, prochain passage
   (`(desactive)` pour un job désactivé), puis la date et le message de la dernière exécution
   en échec.

### Aperçu de la sortie

Dans une PDB, sur une base dont aucun job n'est `BROKEN` ni `FAILED`, et dont deux jobs
échouent pourtant à chaque passage :

```
SQL> @01-jobs-qui-echouent-en-silence.sql

=========================================================================
JOBS QUI ECHOUENT EN SILENCE  ==  lecture seule, aucune modification
=========================================================================

=== SECTION 1 : conteneur ================================================
Les vues des jobs ne montrent que ce conteneur. Depuis CDB$ROOT, les
jobs des PDB ne sont pas visibles : lance le script dans chaque PDB.

(sur Oracle 11g la ligne suivante rend ORA-02003 : pas de conteneurs, attendu)

CONTENEUR COURANT
------------------------------
ORCLPDB1

1 ligne selectionnee.


=== SECTION 2 : bilan selon les etats des jobs ===========================
Les regles d une supervision continue : BROKEN, FAILED, retards. La
colonne ECHOUENT SANS CHANGER D ETAT compte ce que l etat ne montre pas.


                                        ECHOUENT
                         EN         SANS CHANGER
  JOBS BROKEN FAILED RETARD ACTIVES       D ETAT LECTURE
------ ------ ------ ------ ------- ------------ ----------------------------------------------------------------
    12      0      0      0      12            2 OK SELON LES ETATS, MAIS 2 JOB(S) EN ECHEC : SECTION 3

1 ligne selectionnee.


=== SECTION 3 : les jobs a regarder ======================================
BROKEN, FAILED, en retard, en echec a leur dernier passage, ou qui ont
deja echoue (ECHECS > 0, lu ECHECS PASSES). Un job qui se repete garde
l etat SCHEDULED meme s il echoue a chaque passage. DERNIER INCONNU :
passage absent de l historique (purge, ou journalisation partielle).
Section vide : aucun job de ce conteneur n est dans ces cas.


                                                                   LIMITE      DERNIER
PROPRIETAIRE   JOB                          ETAT            ECHECS D ECHECS    PASSAGE   LECTURE
-------------- ---------------------------- --------------- ------ ----------- --------- ------------------------------------
APP_PAIE       PURGE_HISTO_NUIT             SCHEDULED           87 AUCUNE      FAILED    ECHOUE, RELANCE SANS LIMITE
COMPTA         EXPORT_ECRITURES             SCHEDULED            2 5           FAILED    ECHOUE, BROKEN A 5 ECHECS

2 lignes selectionnees.


=== SECTION 4 : derniere erreur et horaires des memes jobs ===============
Date et message viennent de l historique d execution. Absent : purge,
journalisation partielle, ou aucun echec enregistre pour ce job.


                                         DERNIER          PROCHAIN
JOB                                      DEBUT            PASSAGE          DERNIERE ERREUR : DATE ET MESSAGE (HISTORIQUE D EXECUTION)
---------------------------------------- ---------------- ---------------- --------------------------------------------------------------------
APP_PAIE.PURGE_HISTO_NUIT                30/11/2026 02:00 01/12/2026 02:00 30/11 02:00 ORA-00942: table or view does not exist ORA-06512: at li
COMPTA.EXPORT_ECRITURES                  30/11/2026 22:30 01/12/2026 22:30 30/11 22:30 ORA-01031: insufficient privileges ORA-06512: at "COMPTA

2 lignes selectionnees.


=========================================================================
Fin. Aucune modification n a ete faite sur cette base.
=========================================================================
```

**Lecture.** Le bilan applique les règles des états : rien de `BROKEN`, rien de `FAILED`,
rien en retard. Sans la dernière colonne, tout serait vert. Elle compte deux jobs en échec.

La section 3 les nomme. `PURGE_HISTO_NUIT` a échoué 87 fois, et comme il n'a pas de limite
d'échecs, Oracle le relancera cette nuit à 02:00, puis la suivante. `EXPORT_ECRITURES` a une
limite de 5 échecs : au cinquième, il passera `BROKEN` et ne s'exécutera plus du tout. La
section 4 donne la cause des deux : une table qui n'existe plus, un droit qui manque.

Un job peut aussi apparaître avec la lecture `ECHECS PASSES, DERNIER SUCCEEDED` : son dernier
passage a réussi, mais il a déjà échoué. Rapproche alors `ECHECS` de `LIMITE` : sur la base
de test, un succès n'a pas remis le compteur à zéro, et un job à 1 échec avec une limite de 2
est passé `BROKEN` à l'échec suivant (voir *Portée et limites*).

Si `ECHECS` atteint déjà `LIMITE` sans que le job soit `BROKEN`, la lecture est `LIMITE
DEPASSEE, NE PART PLUS` : c'est le cas d'une limite posée après coup, sous le nombre d'échecs
déjà atteint. Le job ne passera pas `BROKEN`, il ne part simplement plus (voir *Portée et
limites*).

### Ce que le script ne fait pas

- **Il ne relance, ne corrige et ne réactive rien.** Il lit.
- **Il ne lit pas `DBA_JOBS`**, la vue de l'ancien `DBMS_JOB`. Seuls les jobs du
  planificateur (`DBMS_SCHEDULER`) sont couverts.
- **Il écarte les jobs des comptes fournis par Oracle** (`SYS`, `SYSTEM`, `XDB`...). La liste
  figure en tête de chaque requête. Un compte fourni par Oracle qui n'y serait pas
  apparaîtrait comme applicatif.
- **Il ne voit que l'historique encore présent.** L'historique d'exécution est purgé selon
  la rétention du planificateur, 30 jours par défaut. Un dernier passage qui n'y figure plus
  est lu `ECHECS PASSES, DERNIER INCONNU`, avec `(absent)` dans la colonne du dernier passage.
- **Les chaînes de jobs** (état `CHAIN_STALLED`) ne sont pas interprétées à part.

### Vérifier que le script détecte

Sur une base de **test** uniquement, en SYSDBA. Trois jobs qui échouent, un de chaque sorte :

```sql
ALTER SESSION SET CONTAINER = <votre_pdb>;
CREATE USER batch_user IDENTIFIED BY "Mot_De_Passe_A_Changer1";
GRANT CREATE SESSION, CREATE JOB TO batch_user;

BEGIN
  DBMS_SCHEDULER.CREATE_JOB(
    job_name        => 'BATCH_USER.PURGE_NUIT',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'BEGIN RAISE_APPLICATION_ERROR(-20001, ''table cible absente''); END;',
    start_date      => SYSTIMESTAMP,
    repeat_interval => 'FREQ=MINUTELY;INTERVAL=1',
    enabled         => FALSE);
  DBMS_SCHEDULER.CREATE_JOB(
    job_name        => 'BATCH_USER.EXPORT_COMPTA',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'BEGIN RAISE_APPLICATION_ERROR(-20002, ''repertoire d export introuvable''); END;',
    start_date      => SYSTIMESTAMP,
    repeat_interval => 'FREQ=MINUTELY;INTERVAL=1',
    enabled         => FALSE);
  DBMS_SCHEDULER.SET_ATTRIBUTE('BATCH_USER.EXPORT_COMPTA', 'max_failures', 2);
  DBMS_SCHEDULER.CREATE_JOB(
    job_name        => 'BATCH_USER.CHARGEMENT_UNIQUE',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'BEGIN RAISE_APPLICATION_ERROR(-20003, ''fichier source vide''); END;',
    start_date      => SYSTIMESTAMP,
    enabled         => FALSE,
    auto_drop       => FALSE);
  DBMS_SCHEDULER.ENABLE('BATCH_USER.PURGE_NUIT');
  DBMS_SCHEDULER.ENABLE('BATCH_USER.EXPORT_COMPTA');
  DBMS_SCHEDULER.ENABLE('BATCH_USER.CHARGEMENT_UNIQUE');
END;
/
```

Attends deux ou trois minutes, puis lance le script **dans la PDB**. Ce que tu dois voir,
et ce que la base de test a rendu pour ce dépôt :

- section 2 : `CRITIQUE : 1 JOB(S) BROKEN`, et `1` dans la colonne des jobs qui échouent
  sans changer d'état ;
- section 3 : `EXPORT_COMPTA` en `BROKEN`, lu `NE S EXECUTE PLUS` ; `CHARGEMENT_UNIQUE` en
  `FAILED`, lu `EN ECHEC, DESACTIVE` ; `PURGE_NUIT` en `SCHEDULED`, lu `ECHOUE, RELANCE
  SANS LIMITE`, avec un échec de plus à chaque minute ;
- section 4 : la date et le message `ORA-2000x` de chacun.

Lance-le ensuite **depuis `CDB$ROOT`** : aucun job, et la lecture `AUCUN JOB APPLICATIF
ICI. EN CDB$ROOT : LANCE-LE DANS CHAQUE PDB`. C'est la preuve que la racine ne voit pas les
jobs de la PDB.

Remise en état, dans la PDB, à ne pas oublier : `PURGE_NUIT` échoue chaque minute tant
qu'il existe.

```sql
BEGIN
  FOR j IN (SELECT job_name FROM dba_scheduler_jobs WHERE owner = 'BATCH_USER') LOOP
    DBMS_SCHEDULER.DROP_JOB('BATCH_USER.' || j.job_name, force => TRUE);
  END LOOP;
END;
/
DROP USER batch_user CASCADE;
```

Deux pièges de manipulation : `sqlplus / as sysdba` atterrit dans `CDB$ROOT`, d'où le
`ALTER SESSION SET CONTAINER` en premier ; et un commentaire `--` placé sur la même ligne
qu'un `;` empêche l'instruction de s'exécuter.

### Privilèges requis

| Section | Vue | Privilège |
|---|---|---|
| 1 | aucune (`SYS_CONTEXT`) | aucun |
| 2 à 4 | `DBA_SCHEDULER_JOBS`, `DBA_SCHEDULER_JOB_RUN_DETAILS` | `SELECT` sur ces deux vues, ou `SELECT_CATALOG_ROLE` |

Aucune vue sous licence. Exécuté dans la PDB avec un compte qui n'avait que ces deux
`SELECT`, et rien d'autre.

### Portée et limites

- **CDB / PDB : lance-le dans chaque PDB.** Sur la base de test, lors du même essai : trois
  jobs dont un `BROKEN` vus depuis la PDB, aucun depuis `CDB$ROOT`. Le bilan le dit au lieu
  d'afficher « rien à signaler ».
- **L'état d'un job qui se répète a été mesuré sur 21c XE.** La vue de référence liste les
  états possibles sans décrire quand chacun s'applique. Sur une autre version, la section 3
  reste juste : elle lit aussi le dernier passage, pas seulement l'état.
- **`max_failures` compte les échecs, même séparés par des succès, sur 21c XE.** Le manuel
  se contredit : la page de l'attribut parle d'échecs sur des passages consécutifs
  (p. 146-120), celle d'`auto_drop` d'un job désactivé « *when it has failed max_failures
  times* » (p. 146-117). Mesuré sur la base de test, avec une limite de 2 et un passage
  toutes les 10 secondes : échec, succès, échec donne `BROKEN` ; échec, succès, succès,
  échec aussi. Un succès n'a pas remis `FAILURE_COUNT` à zéro. La lecture
  `BROKEN A n ECHECS` reste vraie dans les deux cas.
- **Réactiver un job remet `ECHECS` à 0.** `ENABLE` sur un job désactivé remet à zéro
  `RUN_COUNT`, `FAILURE_COUNT` et `RETRY_COUNT` (p. 146-93). Mesuré sur la base de test : un
  job `BROKEN` à 2 échecs, réactivé, affiche `ECHECS` à 0, un dernier passage `FAILED`, la
  lecture `ECHOUE, BROKEN A 2 ECHECS` et son erreur en section 4. Sa limite repart de zéro.
- **Une limite posée sous le nombre d'échecs déjà atteint arrête le job sans le passer
  `BROKEN`.** Mesuré sur la base de test : un job à 5 échecs, limite posée à 2, n'a plus fait
  aucun passage. Il est resté `SCHEDULED` et activé, sa prochaine exécution figée. Le manuel
  ne décrit pas ce cas. Le script le lit `LIMITE DEPASSEE, NE PART PLUS`, et le bilan le
  compte en retard une fois son heure passée. Pour repartir, `DISABLE` puis `ENABLE` remet
  ses compteurs à zéro (p. 146-93) : mesuré, le job est reparti et, comme il échouait
  toujours, il est passé `BROKEN` au deuxième échec.
- **Le dernier passage n'est lu que s'il est dans l'historique.** La ligne la plus récente
  ne compte que si elle date du dernier démarrage du job (`LOG_DATE` égale ou postérieure à
  `LAST_START_DATE`). Sinon, la lecture est `DERNIER INCONNU`, ou `PASSAGE EN COURS` pendant
  un passage. Trois cas où l'historique ne donne pas le dernier passage, tous mesurés sur la
  base de test :
  - **la classe du job ne journalise que les échecs, ou rien** (`LOGGING_FAILED_RUNS`,
    `LOGGING_OFF`). Un job qui a échoué une fois puis réussi, dans une classe qui ne
    journalise que les échecs, est lu `DERNIER INCONNU`, pas en échec. Un job qui échoue à
    chaque passage dans une classe qui ne journalise rien est lu `DERNIER INCONNU`, avec ses
    échecs comptés, et le bilan le signale (`ONT DEJA ECHOUE`) ;
  - **un job supprimé puis recréé sous le même nom.** Oracle garde l'historique de l'ancien,
    même après la suppression de son propriétaire. Le job recréé n'est pas listé, ni avant
    son premier passage ni pendant ;
  - **la purge** de l'historique, vue plus haut.

  La section 4 montre la dernière erreur si le job compte des échecs, ou si son dernier
  passage a échoué. Sinon, elle affiche `(aucun echec compte pour ce job)` : une erreur plus
  ancienne de l'historique peut venir d'un ancien job du même nom, ou d'avant une
  réactivation.
- **Jobs en mémoire (*in-memory*)** : Oracle n'y renseigne pas `FAILURE_COUNT`. Pour eux, la
  colonne `ECHECS` reste vide : seuls l'état, un retard ou un dernier passage en échec les
  font apparaître. Écrit d'après la documentation, pas exécuté.
- **En retard, sans marge.** Un job dont l'heure vient de passer peut apparaître en retard
  quelques secondes, le temps qu'il démarre.
- **Le message d'erreur vient de `ADDITIONAL_INFO`**, qui porte l'erreur sur la base de test.
  La colonne `ERRORS` de la même vue n'est pas utilisée.
- **RAC : hors périmètre.**
- **Versions : ce qui est visé, ce qui est vérifié.** Écrit pour Oracle 11.2 et supérieur,
  sans syntaxe récente ; sur 11g, la ligne `CONTENEUR COURANT` rend `ORA-02003`, attendu.
  Exécuté sur **Oracle 21c Express Edition 21.0.0.0.0**, base multitenant : dans la PDB et
  depuis `CDB$ROOT` en SYSDBA, puis dans la PDB avec le compte de lecture restreint. Pas
  encore exécuté sur 11.2 ni sur 19c. L'aperçu ci-dessus est fictif.

### Sources

Comportement d'Oracle : *Oracle Database 19c PL/SQL Packages and Types Reference*,
`DBMS_SCHEDULER`, table 146-83 des attributs de job, p. 146-120 (`max_failures` :
« *the number of times a job can fail on consecutive scheduled runs before it is
automatically disabled* », « *By default, it is set to NULL, which indicates that new
instances of the job are started regardless of how many previous instances have failed* »),
p. 146-117 (attribut `auto_drop` : « *A job is automatically disabled when it has failed
max_failures times* »), p. 146-118 (sans `end_date`, « *the job repeats forever unless
max_runs or max_failures is set* »), table 146-84 p. 146-123 (événements `job_broken` et
`job_chain_stalled`), p. 146-104 (`PURGE_LOG` : « *By default, the Scheduler automatically
purges all rows in the job log and window log that are older than 30 days* »), p. 146-120
(attribut `logging_level` du job : `LOGGING_FAILED_RUNS`, « *The Scheduler logs only jobs
that failed* », et « *the logging level of the job class takes precedence* »), table 146-88
p. 146-126 (classe de jobs, `LOGGING_OFF` : « *No logging is performed for any jobs in this
class* »), §146.6.46 p. 146-93 (`ENABLE` : « *Enabling a disabled job also resets the job
RUN_COUNT, FAILURE_COUNT and RETRY_COUNT columns* ») ; *Oracle Database 19c Reference*, §3.53 `ALL_SCHEDULER_JOBS`, p. 3-55 à 3-57
(`STATE`, `FAILURE_COUNT`, `MAX_FAILURES` « *before being marked broken* »,
`LAST_START_DATE`, `NEXT_RUN_DATE`, et pour les jobs en mémoire « *the FAILURE_COUNT column
is not populated* »), §3.52 `ALL_SCHEDULER_JOB_RUN_DETAILS`, p. 3-54 (`LOG_DATE`, `STATUS`,
`ERROR#`, `ADDITIONAL_INFO`).

---

Nouveaux scripts régulièrement. Pour être prévenu,
**[suivez-moi sur LinkedIn](https://www.linkedin.com/in/omar-sall)**.

Je construis **Deynao**, la supervision continue des parcs Oracle on-premise : en lecture
seule, sans agent sur les serveurs de bases, aucun flux transmis à l'éditeur. En phase
d'évaluation, sur vos propres bases : [deynao.fr](https://deynao.fr)
