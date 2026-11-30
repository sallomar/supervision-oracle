-- ===========================================================================
-- SCRIPT        : 01-jobs-qui-echouent-en-silence.sql
-- OBJECTIF      : Quels jobs du planificateur ne s executent plus, et lesquels
--                 echouent a chaque passage sans que leur etat ne change.
-- VUES          : DBA_SCHEDULER_JOBS et DBA_SCHEDULER_JOB_RUN_DETAILS
--                 (sections 2 a 4)
-- PRIVILEGES    : SELECT sur DBA_SCHEDULER_JOBS et DBA_SCHEDULER_JOB_RUN_DETAILS
--                 (ou SELECT_CATALOG_ROLE). Aucune vue sous licence.
-- LECTURE SEULE : que des SELECT. Aucun DDL, aucun DML, aucun ALTER.
-- ECRIT POUR    : Oracle 11.2 et superieur. Sur 11g, la ligne CONTENEUR rend
--                 ORA-02003 (pas de conteneurs) : c est attendu, ignore-la.
-- EXECUTE SUR   : Oracle 21c Express Edition 21.0.0.0.0, base multitenant, dans
--                 la PDB et depuis CDB$ROOT en SYSDBA, puis dans la PDB avec un
--                 compte qui n a que les deux SELECT ci-dessus. Pas encore
--                 execute sur 11.2 ni sur 19c.
-- CDB           : les vues DBA_SCHEDULER_* ne montrent que le CONTENEUR COURANT.
--                 Lance-le DANS chaque PDB : depuis CDB$ROOT tu ne vois que les
--                 jobs de la racine, et le bilan peut y rendre zero.
-- PERIMETRE     : bases SINGLE-INSTANCE. Jobs du planificateur (DBMS_SCHEDULER)
--                 seulement : la vue DBA_JOBS (ancien DBMS_JOB) n est pas lue.
-- A SAVOIR      : les jobs des comptes fournis par Oracle (SYS, SYSTEM, XDB...)
--                 sont exclus, liste en tete de chaque requete. L historique
--                 d execution est purge selon la retention du planificateur
--                 (30 jours par defaut) : un echec ancien peut ne plus y figurer.
-- USAGE         : SQL> @01-jobs-qui-echouent-en-silence.sql
--
-- Limites connues (conteneurs, historique, comptes exclus) : README du dossier.
-- ===========================================================================

SET DEFINE OFF
SET LINESIZE 160
SET PAGESIZE 100
SET FEEDBACK ON
SET TRIMSPOOL ON
SET TAB OFF
CLEAR COLUMNS

PROMPT
PROMPT =========================================================================
PROMPT  JOBS QUI ECHOUENT EN SILENCE  ==  lecture seule, aucune modification
PROMPT =========================================================================
PROMPT
PROMPT === SECTION 1 : conteneur ================================================
PROMPT  Les vues des jobs ne montrent que ce conteneur. Depuis CDB$ROOT, les
PROMPT  jobs des PDB ne sont pas visibles : lance le script dans chaque PDB.
PROMPT

COLUMN conteneur FORMAT A30 HEADING "CONTENEUR COURANT"

PROMPT  (sur Oracle 11g la ligne suivante rend ORA-02003 : pas de conteneurs, attendu)
SELECT SYS_CONTEXT('USERENV', 'CON_NAME') AS conteneur FROM dual;

PROMPT
PROMPT === SECTION 2 : bilan selon les etats des jobs ===========================
PROMPT  Les regles d une supervision continue : BROKEN, FAILED, retards. La
PROMPT  colonne ECHOUENT SANS CHANGER D ETAT compte ce que l etat ne montre pas.
PROMPT

COLUMN nb_jobs   FORMAT 99990 HEADING "JOBS"
COLUMN nb_broken FORMAT 99990 HEADING "BROKEN"
COLUMN nb_failed FORMAT 99990 HEADING "FAILED"
COLUMN nb_retard FORMAT 99990 HEADING "EN|RETARD"
COLUMN nb_actifs FORMAT 99990 HEADING "ACTIVES"
COLUMN nb_muets  FORMAT 99990 HEADING "ECHOUENT|SANS CHANGER|D ETAT"
COLUMN bilan     FORMAT A64   HEADING "LECTURE"

WITH j AS (
    SELECT owner, job_name, state, enabled, next_run_date, failure_count, last_start_date
    FROM   dba_scheduler_jobs
    WHERE  owner NOT IN (
        'ANONYMOUS','APEX_030200','APEX_040000','APEX_040200','APEX_050000',
        'APEX_200100','APEX_200200','APEX_210100','APEX_210200','APEX_PUBLIC_USER',
        'APPQOSSYS','AUDSYS','BI','CTXSYS','DBSFWUSER','DBSNMP','DIP','DMSYS','DVF',
        'DVSYS','EXFSYS','FLOWS_030000','FLOWS_040000','FLOWS_050000','FLOWS_FILES',
        'GGSYS','GSMADMIN_INTERNAL','GSMCATUSER','GSMROOTUSER','GSMUSER','HR','IX',
        'LBACSYS','LOGSTDBY_ADMINISTRATOR','MDDATA','MDSYS','MGMT_VIEW','OE',
        'OJVMSYS','OLAPSYS','OLAP_USER','ORACLE_OCM','ORDDATA','ORDPLUGINS','ORDSYS',
        'OUTLN','OWBSYS','OWBSYS_AUDIT','PERFSTAT','PM','PUBLIC',
        'REMOTE_SCHEDULER_AGENT','SCOTT','SH','SI_INFORMTN_SCHEMA',
        'SPATIAL_CSW_ADMIN_USR','SPATIAL_WFS_ADMIN_USR','SQLTXPLAIN','SYS','SYS$UMF',
        'SYSAUX','SYSBACKUP','SYSDG','SYSKM','SYSMAN','SYSRAC','SYSTEM','WKPROXY',
        'WKSYS','WK_TEST','WMSYS','XDB','XS$NULL')
), d AS (
    SELECT owner, job_name, status, log_date,
           ROW_NUMBER() OVER (PARTITION BY owner, job_name ORDER BY log_date DESC) AS rang
    FROM   dba_scheduler_job_run_details
    WHERE  (owner, job_name) IN (SELECT owner, job_name FROM j)
), c AS (
    SELECT COUNT(*) AS nb_jobs,
           NVL(SUM(CASE WHEN j.state = 'BROKEN' THEN 1 ELSE 0 END), 0) AS nb_broken,
           NVL(SUM(CASE WHEN j.state = 'FAILED' THEN 1 ELSE 0 END), 0) AS nb_failed,
           NVL(SUM(CASE WHEN j.enabled = 'TRUE' AND j.state <> 'RUNNING'
                         AND j.next_run_date < SYSTIMESTAMP THEN 1 ELSE 0 END), 0) AS nb_retard,
           NVL(SUM(CASE WHEN j.enabled = 'TRUE' THEN 1 ELSE 0 END), 0) AS nb_actifs,
           NVL(SUM(CASE WHEN j.enabled = 'TRUE' AND j.state = 'SCHEDULED' THEN 1 ELSE 0 END), 0) AS nb_planifies,
           NVL(SUM(CASE WHEN j.state NOT IN ('BROKEN', 'FAILED') AND j.enabled = 'TRUE'
                         AND d.status = 'FAILED' THEN 1 ELSE 0 END), 0) AS nb_muets,
           NVL(SUM(CASE WHEN j.state NOT IN ('BROKEN', 'FAILED')
                         AND NOT (j.enabled = 'TRUE' AND NVL(d.status, '-') = 'FAILED')
                         AND j.failure_count > 0 THEN 1 ELSE 0 END), 0) AS nb_passes
    FROM   j
    -- Dernier passage = ligne la plus recente, SI elle date du dernier demarrage de CE job.
    LEFT JOIN d ON d.owner = j.owner AND d.job_name = j.job_name AND d.rang = 1
               AND d.log_date >= j.last_start_date
)
SELECT nb_jobs, nb_broken, nb_failed, nb_retard, nb_actifs, nb_muets,
       CASE
           WHEN nb_jobs = 0             THEN 'AUCUN JOB APPLICATIF ICI. EN CDB$ROOT : LANCE-LE DANS CHAQUE PDB'
           WHEN nb_broken > 0           THEN 'CRITIQUE : ' || nb_broken || ' JOB(S) BROKEN, NE S EXECUTENT PLUS'
           WHEN nb_failed > nb_jobs * 0.30 THEN 'CRITIQUE : PLUS DE 30 % DES JOBS EN ETAT FAILED'
           WHEN nb_actifs = 0           THEN 'CRITIQUE : AUCUN JOB ACTIVE'
           WHEN nb_retard >= 3          THEN 'CRITIQUE : ' || nb_retard || ' JOBS EN RETARD'
           WHEN nb_failed > 0           THEN 'ATTENTION : ' || nb_failed || ' JOB(S) EN ETAT FAILED'
           WHEN nb_retard >= 1          THEN 'ATTENTION : ' || nb_retard || ' JOB(S) EN RETARD'
           WHEN nb_planifies = 0        THEN 'ATTENTION : JOBS ACTIVES, AUCUN PLANIFIE'
           WHEN nb_muets > 0            THEN 'OK SELON LES ETATS, MAIS ' || nb_muets || ' JOB(S) EN ECHEC : SECTION 3'
           WHEN nb_passes > 0           THEN 'OK SELON LES ETATS, MAIS ' || nb_passes || ' JOB(S) ONT DEJA ECHOUE : SECTION 3'
           ELSE                              'OK'
       END AS bilan
FROM c;

PROMPT
PROMPT === SECTION 3 : les jobs a regarder ======================================
PROMPT  BROKEN, FAILED, en retard, en echec a leur dernier passage, ou qui ont
PROMPT  deja echoue (ECHECS > 0, lu ECHECS PASSES). Un job qui se repete garde
PROMPT  l etat SCHEDULED meme s il echoue a chaque passage. DERNIER INCONNU :
PROMPT  passage absent de l historique (purge, ou journalisation partielle).
PROMPT  Section vide : aucun job de ce conteneur n est dans ces cas.
PROMPT

COLUMN proprietaire FORMAT A14   HEADING "PROPRIETAIRE"
COLUMN job          FORMAT A28   HEADING "JOB"
COLUMN etat         FORMAT A15   HEADING "ETAT"
COLUMN nb_echecs    FORMAT 99990 HEADING "ECHECS"
COLUMN limite       FORMAT A11   HEADING "LIMITE|D ECHECS"
COLUMN dernier      FORMAT A9    HEADING "DERNIER|PASSAGE"
COLUMN lecture      FORMAT A36   HEADING "LECTURE"

-- LIMITE D ECHECS = MAX_FAILURES. Vide par defaut : Oracle relance le job sans fin.
WITH j AS (
    SELECT owner, job_name, state, enabled, failure_count, max_failures, next_run_date,
           last_start_date
    FROM   dba_scheduler_jobs
    WHERE  owner NOT IN (
        'ANONYMOUS','APEX_030200','APEX_040000','APEX_040200','APEX_050000',
        'APEX_200100','APEX_200200','APEX_210100','APEX_210200','APEX_PUBLIC_USER',
        'APPQOSSYS','AUDSYS','BI','CTXSYS','DBSFWUSER','DBSNMP','DIP','DMSYS','DVF',
        'DVSYS','EXFSYS','FLOWS_030000','FLOWS_040000','FLOWS_050000','FLOWS_FILES',
        'GGSYS','GSMADMIN_INTERNAL','GSMCATUSER','GSMROOTUSER','GSMUSER','HR','IX',
        'LBACSYS','LOGSTDBY_ADMINISTRATOR','MDDATA','MDSYS','MGMT_VIEW','OE',
        'OJVMSYS','OLAPSYS','OLAP_USER','ORACLE_OCM','ORDDATA','ORDPLUGINS','ORDSYS',
        'OUTLN','OWBSYS','OWBSYS_AUDIT','PERFSTAT','PM','PUBLIC',
        'REMOTE_SCHEDULER_AGENT','SCOTT','SH','SI_INFORMTN_SCHEMA',
        'SPATIAL_CSW_ADMIN_USR','SPATIAL_WFS_ADMIN_USR','SQLTXPLAIN','SYS','SYS$UMF',
        'SYSAUX','SYSBACKUP','SYSDG','SYSKM','SYSMAN','SYSRAC','SYSTEM','WKPROXY',
        'WKSYS','WK_TEST','WMSYS','XDB','XS$NULL')
), d AS (
    SELECT owner, job_name, status, log_date,
           ROW_NUMBER() OVER (PARTITION BY owner, job_name ORDER BY log_date DESC) AS rang
    FROM   dba_scheduler_job_run_details
    WHERE  (owner, job_name) IN (SELECT owner, job_name FROM j)
)
SELECT j.owner                                    AS proprietaire,
       j.job_name                                 AS job,
       j.state                                    AS etat,
       j.failure_count                            AS nb_echecs,
       NVL(TO_CHAR(j.max_failures), 'AUCUNE')     AS limite,
       CASE WHEN j.state = 'RUNNING' THEN 'EN COURS'
            WHEN j.last_start_date IS NULL THEN '(aucun)'
            ELSE NVL(d.status, '(absent)')
       END                                        AS dernier,
       CASE
           WHEN j.state = 'BROKEN' THEN 'NE S EXECUTE PLUS'
           WHEN j.state = 'FAILED' AND j.enabled = 'FALSE' THEN 'EN ECHEC, DESACTIVE'
           WHEN j.state = 'FAILED' THEN 'EN ECHEC'
           WHEN j.enabled = 'TRUE' AND j.failure_count >= j.max_failures
                THEN 'LIMITE DEPASSEE, NE PART PLUS'
           WHEN d.status = 'FAILED' AND j.enabled = 'TRUE' AND j.max_failures IS NULL
                THEN 'ECHOUE, RELANCE SANS LIMITE'
           WHEN d.status = 'FAILED' AND j.enabled = 'TRUE'
                THEN 'ECHOUE, BROKEN A ' || j.max_failures || ' ECHECS'
           WHEN j.enabled = 'TRUE' AND j.state <> 'RUNNING' AND j.next_run_date < SYSTIMESTAMP
                THEN 'EN RETARD SUR SON HORAIRE'
           WHEN j.state = 'RUNNING' THEN 'ECHECS PASSES, PASSAGE EN COURS'
           WHEN d.status IS NULL THEN 'ECHECS PASSES, DERNIER INCONNU'
           ELSE 'ECHECS PASSES, DERNIER ' || d.status
       END                                        AS lecture
FROM   j
LEFT JOIN d ON d.owner = j.owner AND d.job_name = j.job_name AND d.rang = 1
           AND d.log_date >= j.last_start_date
WHERE  j.state IN ('BROKEN', 'FAILED')
   OR  (j.enabled = 'TRUE' AND j.state <> 'RUNNING' AND j.next_run_date < SYSTIMESTAMP)
   OR  j.failure_count > 0
   OR  d.status = 'FAILED'
ORDER BY CASE WHEN j.state = 'BROKEN' THEN 1
              WHEN j.state = 'FAILED' THEN 2
              WHEN d.status = 'FAILED' THEN 3
              ELSE 4 END,
         j.owner, j.job_name;

PROMPT
PROMPT === SECTION 4 : derniere erreur et horaires des memes jobs ===============
PROMPT  Date et message viennent de l historique d execution. Absent : purge,
PROMPT  journalisation partielle, ou aucun echec enregistre pour ce job.
PROMPT

COLUMN job_complet   FORMAT A40 HEADING "JOB"
COLUMN dernier_debut FORMAT A16 HEADING "DERNIER|DEBUT"
COLUMN prochain      FORMAT A16 HEADING "PROCHAIN|PASSAGE"
COLUMN erreur        FORMAT A68 HEADING "DERNIERE ERREUR : DATE ET MESSAGE (HISTORIQUE D EXECUTION)"

WITH j AS (
    SELECT owner, job_name, state, enabled, failure_count, last_start_date, next_run_date
    FROM   dba_scheduler_jobs
    WHERE  owner NOT IN (
        'ANONYMOUS','APEX_030200','APEX_040000','APEX_040200','APEX_050000',
        'APEX_200100','APEX_200200','APEX_210100','APEX_210200','APEX_PUBLIC_USER',
        'APPQOSSYS','AUDSYS','BI','CTXSYS','DBSFWUSER','DBSNMP','DIP','DMSYS','DVF',
        'DVSYS','EXFSYS','FLOWS_030000','FLOWS_040000','FLOWS_050000','FLOWS_FILES',
        'GGSYS','GSMADMIN_INTERNAL','GSMCATUSER','GSMROOTUSER','GSMUSER','HR','IX',
        'LBACSYS','LOGSTDBY_ADMINISTRATOR','MDDATA','MDSYS','MGMT_VIEW','OE',
        'OJVMSYS','OLAPSYS','OLAP_USER','ORACLE_OCM','ORDDATA','ORDPLUGINS','ORDSYS',
        'OUTLN','OWBSYS','OWBSYS_AUDIT','PERFSTAT','PM','PUBLIC',
        'REMOTE_SCHEDULER_AGENT','SCOTT','SH','SI_INFORMTN_SCHEMA',
        'SPATIAL_CSW_ADMIN_USR','SPATIAL_WFS_ADMIN_USR','SQLTXPLAIN','SYS','SYS$UMF',
        'SYSAUX','SYSBACKUP','SYSDG','SYSKM','SYSMAN','SYSRAC','SYSTEM','WKPROXY',
        'WKSYS','WK_TEST','WMSYS','XDB','XS$NULL')
), d AS (
    SELECT owner, job_name, status, error#, additional_info, log_date,
           ROW_NUMBER() OVER (PARTITION BY owner, job_name ORDER BY log_date DESC) AS rang,
           ROW_NUMBER() OVER (PARTITION BY owner, job_name,
                                           CASE WHEN status = 'FAILED' THEN 1 ELSE 0 END
                              ORDER BY log_date DESC) AS rang_statut
    FROM   dba_scheduler_job_run_details
    WHERE  (owner, job_name) IN (SELECT owner, job_name FROM j)
)
SELECT j.owner || '.' || j.job_name                         AS job_complet,
       TO_CHAR(j.last_start_date, 'DD/MM/YYYY HH24:MI')     AS dernier_debut,
       CASE WHEN j.enabled = 'FALSE' THEN '(desactive)'
            ELSE TO_CHAR(j.next_run_date, 'DD/MM/YYYY HH24:MI')
       END                                                  AS prochain,
       CASE WHEN e.log_date IS NULL AND j.failure_count = 0 THEN '(aucun echec compte pour ce job)'
            WHEN e.log_date IS NULL THEN '(aucune dans l historique)'
            ELSE SUBSTR(TO_CHAR(e.log_date, 'DD/MM HH24:MI') || ' ' ||
                        REPLACE(REPLACE(NVL(e.additional_info,
                            CASE WHEN e.error# IS NOT NULL THEN 'ORA-' || TO_CHAR(e.error#, 'FM00000') END),
                            CHR(13), ' '), CHR(10), ' '), 1, 68)
       END                                                  AS erreur
FROM   j
LEFT JOIN d dern ON dern.owner = j.owner AND dern.job_name = j.job_name AND dern.rang = 1
                AND dern.log_date >= j.last_start_date
-- Echec lu si CE job compte des echecs ou a echoue au dernier passage (ENABLE remet a 0).
LEFT JOIN d e    ON e.owner = j.owner AND e.job_name = j.job_name
                AND e.status = 'FAILED' AND e.rang_statut = 1
                AND j.last_start_date IS NOT NULL
                AND (NVL(j.failure_count, 1) > 0 OR dern.status = 'FAILED')
WHERE  j.state IN ('BROKEN', 'FAILED')
   OR  (j.enabled = 'TRUE' AND j.state <> 'RUNNING' AND j.next_run_date < SYSTIMESTAMP)
   OR  j.failure_count > 0
   OR  dern.status = 'FAILED'
ORDER BY CASE WHEN j.state = 'BROKEN' THEN 1
              WHEN j.state = 'FAILED' THEN 2
              WHEN dern.status = 'FAILED' THEN 3
              ELSE 4 END,
         j.owner, j.job_name;

CLEAR COLUMNS
PROMPT
PROMPT =========================================================================
PROMPT  Fin. Aucune modification n a ete faite sur cette base.
PROMPT =========================================================================
PROMPT
