-- ===========================================================================
-- SCRIPT        : 01-base-concernee-par-les-failles-de-decembre-2026.sql
-- OBJECTIF      : Premier diagnostic face aux trois failles Oracle Database du
--                 bulletin Oracle du 15/12/2026 (CVE-2026-127507, CVE-2026-127506,
--                 CVE-2026-127508) : version dans les plages publiees, indicateurs
--                 d exposition, verification a faire ensuite.
-- SOURCE        : Oracle Critical Security Patch Update Advisory, December 2026,
--                 Rev 1 (oracle.com/security-alerts/cspudec2026.html)
-- VUES          : V$INSTANCE, V$DATABASE, V$PARAMETER, DBA_REGISTRY,
--                 DBA_REGISTRY_SQLPATCH ; fonctions DBMS_XDB_CONFIG.GETHTTPPORT
--                 et GETHTTPSPORT (EXECUTE accorde a PUBLIC par Oracle).
-- PRIVILEGES    : CREATE SESSION, et SELECT sur V_$INSTANCE, V_$DATABASE,
--                 V_$PARAMETER, DBA_REGISTRY et DBA_REGISTRY_SQLPATCH (ou
--                 SELECT_CATALOG_ROLE). Aucune vue sous licence.
-- LECTURE SEULE : que des SELECT. Aucun DDL, aucun DML, aucune modification.
-- ECRIT POUR    : Oracle 19c et superieur (VERSION_FULL, EDITION). Avant 19c,
--                 seule la section 1 s execute ; ORA-00904 / ORA-00942 ensuite.
-- EXECUTE SUR   : Oracle 21c Express Edition 21.3.0.0.0, multitenant : PDB et
--                 CDB$ROOT en SYSDBA, PDB avec un compte limite aux droits
--                 ci-dessus. Pas encore execute sur 19c ni sur 23ai.
-- CDB           : ports XML DB lus dans le conteneur courant ; DISPATCHERS vaut
--                 pour l instance. Lancer dans CDB$ROOT ET dans chaque PDB.
-- PERIMETRE     : SINGLE-INSTANCE. En RAC, version de l instance courante seule.
-- USAGE         : SQL> @01-base-concernee-par-les-failles-de-decembre-2026.sql
--
-- Lecture de la sortie, actions et sources : README du dossier.
-- ===========================================================================

SET DEFINE OFF
SET LINESIZE 160
SET PAGESIZE 100
SET FEEDBACK OFF
SET TRIMSPOOL ON
SET TAB OFF
CLEAR COLUMNS

PROMPT
PROMPT ==========================================================================
PROMPT  FAILLES ORACLE DATABASE DU 15/12/2026  ==  premier diagnostic, lecture seule
PROMPT ==========================================================================
PROMPT
PROMPT === 1. VERSION ===========================================================

COLUMN base     FORMAT A12 HEADING "BASE"
COLUMN version  FORMAT A12 HEADING "VERSION"
COLUMN lecture1 FORMAT A80 HEADING "LECTURE"

SELECT d.name    AS base,
       i.version AS version,
       CASE
         WHEN TO_NUMBER(REGEXP_SUBSTR(i.version, '[0-9]+')) IN (19, 21, 23)
           THEN 'VERSION COUVERTE PAR LE BULLETIN'
         WHEN TO_NUMBER(REGEXP_SUBSTR(i.version, '[0-9]+')) < 19
           THEN 'NON COUVERTE PAR LE BULLETIN : A TRAITER COMME CONCERNEE (FIN ICI)'
         ELSE   'NON COUVERTE PAR LE BULLETIN'
       END       AS lecture1
FROM   v$instance i
CROSS JOIN v$database d;

PROMPT
PROMPT === 2. EDITION ET DERNIER PATCH SQL (CE CONTENEUR) =======================
PROMPT  Un patch sans partie SQL n apparait pas ici : opatch lsinventory fait foi.

COLUMN conteneur    FORMAT A20 HEADING "CONTENEUR"
COLUMN version_full FORMAT A12 HEADING "VERSION|COMPLETE"
COLUMN edition      FORMAT A7  HEADING "EDITION"
COLUMN dernier      FORMAT A52 HEADING "DERNIER PATCH SQL"
COLUMN lecture2     FORMAT A45 HEADING "LECTURE"

WITH p AS (
    SELECT action_time, action, status, description,
           ROW_NUMBER() OVER (ORDER BY action_time DESC) AS rang
    FROM   dba_registry_sqlpatch
)
SELECT CASE WHEN d.cdb = 'YES' THEN SYS_CONTEXT('USERENV', 'CON_NAME') ELSE '(NON-CDB)' END AS conteneur,
       i.version_full,
       i.edition,
       NVL2(p.action_time,
            SUBSTR(TO_CHAR(p.action_time, 'DD/MM/YYYY') || ' ' || p.action || ' ' || p.status
                   || ' ' || p.description, 1, 52),
            '(aucun)') AS dernier,
       CASE
         WHEN i.parallel = 'YES'    THEN 'RAC, HORS PERIMETRE : CETTE INSTANCE SEULE'
         WHEN i.edition = 'XE'      THEN 'XE : ORACLE NE FOURNIT AUCUN CORRECTIF'
         WHEN p.action_time IS NULL THEN 'AUCUN PATCH SQL ENREGISTRE'
         WHEN p.action_time < TIMESTAMP '2026-12-15 00:00:00'
                                    THEN 'AUCUN PATCH SQL DEPUIS LE 15/12/2026'
         ELSE                            'PATCH SQL APRES LE 15/12/2026 : A IDENTIFIER'
       END AS lecture2
FROM   v$instance i
CROSS JOIN v$database d
LEFT JOIN p ON p.rang = 1;

PROMPT
PROMPT === 3. VERSION FACE AUX PLAGES DU BULLETIN ===============================

COLUMN faille    FORMAT A15 HEADING "FAILLE"
COLUMN cvss      FORMAT A4  HEADING "CVSS"
COLUMN composant FORMAT A12 HEADING "COMPOSANT"
COLUMN acces     FORMAT A27 HEADING "REQUIS POUR L ATTAQUE"
COLUMN plage     FORMAT A15 HEADING "VERSION"

WITH v AS (
    SELECT TO_NUMBER(REGEXP_SUBSTR(version_full, '[0-9]+', 1, 1)) AS maj,
           TO_NUMBER(REGEXP_SUBSTR(version_full, '[0-9]+', 1, 2)) AS ru,
           TO_NUMBER(REGEXP_SUBSTR(version_full, '[0-9]+', 1, 3)) AS rur
    FROM   v$instance
), f AS (
    -- Fin de plage publiee par Oracle : 2e nombre en 19c et 21c, 3e nombre en 23 (23.26.x).
    SELECT 1 AS ordre, 'CVE-2026-127507' AS faille, '9.8' AS cvss, 'XML DATABASE' AS composant,
           'RESEAU, SANS COMPTE' AS acces, 32 AS fin19, 24 AS fin21, 3 AS fin23 FROM dual
    UNION ALL
    SELECT 2, 'CVE-2026-127506', '9.9', 'ORACLE TEXT', 'COMPTE AVEC CREATE SESSION', 33, 24, 4 FROM dual
    UNION ALL
    SELECT 3, 'CVE-2026-127508', '7.1', 'XML DATABASE', 'COMPTE AVEC CREATE SESSION', NULL, NULL, 4 FROM dual
), c AS (
    SELECT f.ordre, f.faille, f.cvss, f.composant, f.acces,
           CASE
             WHEN v.maj NOT IN (19, 21, 23)                     THEN 'NON COUVERTE'
             WHEN v.maj = 19 AND f.fin19 IS NULL                THEN '23AI SEULEMENT'
             WHEN v.maj = 21 AND f.fin21 IS NULL                THEN '23AI SEULEMENT'
             WHEN v.maj IN (19, 21) AND v.ru < 3                THEN 'AVANT LA PLAGE'
             WHEN v.maj = 23 AND v.ru < 4                       THEN 'AVANT LA PLAGE'
             WHEN v.maj = 19 AND v.ru <= f.fin19                THEN 'DANS LA PLAGE'
             WHEN v.maj = 21 AND v.ru <= f.fin21                THEN 'DANS LA PLAGE'
             WHEN v.maj = 23 AND (v.ru < 26 OR (v.ru = 26 AND v.rur <= f.fin23))
                                                                THEN 'DANS LA PLAGE'
             ELSE                                                    'APRES LA PLAGE'
           END AS plage
    FROM   f
    CROSS JOIN v
)
SELECT faille, cvss, composant, acces, plage
FROM   c
ORDER  BY ordre;

PROMPT
PROMPT === 4. XML DB ET ORACLE TEXT (CE CONTENEUR) ==============================

COLUMN conteneur4 FORMAT A20   HEADING "CONTENEUR"
COLUMN xdb        FORMAT A10   HEADING "XML DB"
COLUMN ctx        FORMAT A11   HEADING "ORACLE TEXT"
COLUMN http       FORMAT 99999 HEADING "PORT|HTTP"
COLUMN https      FORMAT 99999 HEADING "PORT|HTTPS"
COLUMN lecture4   FORMAT A60   HEADING "LECTURE"

WITH x AS (
    SELECT NVL(dbms_xdb_config.gethttpport, 0)  AS http,
           NVL(dbms_xdb_config.gethttpsport, 0) AS https
    FROM   dual
), r AS (
    SELECT MAX(CASE WHEN comp_id = 'XDB'     THEN status END) AS xdb,
           MAX(CASE WHEN comp_id = 'CONTEXT' THEN status END) AS ctx
    FROM   dba_registry
    WHERE  comp_id IN ('XDB', 'CONTEXT')
)
SELECT CASE WHEN d.cdb = 'YES' THEN SYS_CONTEXT('USERENV', 'CON_NAME') ELSE '(NON-CDB)' END AS conteneur4,
       NVL(r.xdb, 'ABSENT') AS xdb,
       NVL(r.ctx, 'ABSENT') AS ctx,
       x.http,
       x.https,
       CASE
         WHEN x.https > 0 THEN 'PORT HTTPS CONFIGURE'
         WHEN d.cdb = 'YES' AND SYS_CONTEXT('USERENV', 'CON_NAME') <> 'CDB$ROOT'
                          THEN 'AUCUN PORT HTTPS CONFIGURE ICI : VERIFIER CDB$ROOT'
         WHEN x.http > 0  THEN 'PORT HTTP CONFIGURE (HTTPS SEUL CITE PAR ORACLE)'
         ELSE                  'AUCUN PORT HTTP(S) CONFIGURE'
       END AS lecture4
FROM   v$database d
CROSS JOIN x
CROSS JOIN r;

PROMPT
PROMPT === 5. DISPATCHER XDB (INSTANCE) =========================================

COLUMN dispatchers FORMAT A60 HEADING "DISPATCHERS"
COLUMN lecture5    FORMAT A60 HEADING "LECTURE"

SELECT NVL(SUBSTR(MAX(value), 1, 60), '(vide)') AS dispatchers,
       CASE
         WHEN MAX(CASE WHEN REGEXP_LIKE(UPPER(value), 'SERVICE *= *[^)]*XDB *\)') THEN 1 END) = 1
           THEN 'DISPATCHER XDB CONFIGURE : VOIE DU LISTENER'
         ELSE   'AUCUN DISPATCHER XDB'
       END AS lecture5
FROM   v$parameter
WHERE  name = 'dispatchers';

PROMPT
PROMPT === BILAN (CE CONTENEUR) =================================================

COLUMN rang_b   NOPRINT
COLUMN rubrique FORMAT A22  HEADING "RUBRIQUE"
COLUMN constat  FORMAT A110 HEADING "CONSTAT"

WITH v AS (
    SELECT TO_NUMBER(REGEXP_SUBSTR(version_full, '[0-9]+', 1, 1)) AS maj,
           TO_NUMBER(REGEXP_SUBSTR(version_full, '[0-9]+', 1, 2)) AS ru,
           TO_NUMBER(REGEXP_SUBSTR(version_full, '[0-9]+', 1, 3)) AS rur
    FROM   v$instance
), f AS (
    -- Bloc f et c identiques a la section 3 : un seul classement des versions.
    SELECT 1 AS ordre, 'CVE-2026-127507' AS faille, '9.8' AS cvss, 'XML DATABASE' AS composant,
           'RESEAU, SANS COMPTE' AS acces, 32 AS fin19, 24 AS fin21, 3 AS fin23 FROM dual
    UNION ALL
    SELECT 2, 'CVE-2026-127506', '9.9', 'ORACLE TEXT', 'COMPTE AVEC CREATE SESSION', 33, 24, 4 FROM dual
    UNION ALL
    SELECT 3, 'CVE-2026-127508', '7.1', 'XML DATABASE', 'COMPTE AVEC CREATE SESSION', NULL, NULL, 4 FROM dual
), c AS (
    SELECT f.ordre, f.faille, f.cvss, f.composant, f.acces,
           CASE
             WHEN v.maj NOT IN (19, 21, 23)                     THEN 'NON COUVERTE'
             WHEN v.maj = 19 AND f.fin19 IS NULL                THEN '23AI SEULEMENT'
             WHEN v.maj = 21 AND f.fin21 IS NULL                THEN '23AI SEULEMENT'
             WHEN v.maj IN (19, 21) AND v.ru < 3                THEN 'AVANT LA PLAGE'
             WHEN v.maj = 23 AND v.ru < 4                       THEN 'AVANT LA PLAGE'
             WHEN v.maj = 19 AND v.ru <= f.fin19                THEN 'DANS LA PLAGE'
             WHEN v.maj = 21 AND v.ru <= f.fin21                THEN 'DANS LA PLAGE'
             WHEN v.maj = 23 AND (v.ru < 26 OR (v.ru = 26 AND v.rur <= f.fin23))
                                                                THEN 'DANS LA PLAGE'
             ELSE                                                    'APRES LA PLAGE'
           END AS plage
    FROM   f
    CROSS JOIN v
), b AS (
    SELECT i.version_full, i.edition,
           CASE WHEN d.cdb = 'YES' THEN SYS_CONTEXT('USERENV', 'CON_NAME') ELSE '(NON-CDB)' END AS conteneur,
           (SELECT COUNT(*) FROM c WHERE plage = 'DANS LA PLAGE')                   AS nb_dans,
           (SELECT COUNT(*) FROM c WHERE plage IN ('NON COUVERTE', 'AVANT LA PLAGE')) AS nb_inconnu,
           NVL(dbms_xdb_config.gethttpsport, 0)                                     AS https,
           (SELECT COUNT(*) FROM v$parameter
            WHERE  name = 'dispatchers'
            AND    REGEXP_LIKE(UPPER(value), 'SERVICE *= *[^)]*XDB *\)'))           AS disp
    FROM   v$instance i
    CROSS JOIN v$database d
)
SELECT 1 AS rang_b, 'CONTENEUR' AS rubrique, conteneur AS constat FROM b
UNION ALL
SELECT 2, 'VERSION',
       version_full || ' ' || edition || ' : ' ||
       CASE
         WHEN nb_inconnu > 0 THEN 'NON EVALUEE PAR LE BULLETIN, A TRAITER COMME CONCERNEE'
         WHEN nb_dans = 1    THEN 'DANS LA PLAGE DE 1 FAILLE SUR 3'
         WHEN nb_dans > 1    THEN 'DANS LA PLAGE DE ' || nb_dans || ' FAILLES SUR 3'
         ELSE                     'HORS DES PLAGES PUBLIEES'
       END
FROM   b
UNION ALL
SELECT 3, 'EXPOSITION POTENTIELLE',
       CASE
         WHEN disp > 0 AND https > 0 THEN 'DISPATCHER XDB + PORT HTTPS ' || https || ' CONFIGURES (A CONFIRMER : LSNRCTL STATUS)'
         WHEN disp > 0               THEN 'DISPATCHER XDB CONFIGURE (A CONFIRMER : LSNRCTL STATUS)'
         WHEN https > 0              THEN 'PORT HTTPS ' || https || ' CONFIGURE (A CONFIRMER : LSNRCTL STATUS)'
         WHEN conteneur NOT IN ('CDB$ROOT', '(NON-CDB)')
                                     THEN 'AUCUN INDICATEUR ICI : VERIFIER AUSSI CDB$ROOT'
         ELSE                             'AUCUN INDICATEUR (A CONFIRMER : LSNRCTL STATUS)'
       END
FROM   b
UNION ALL
SELECT 4, 'SUITE',
       CASE
         WHEN nb_inconnu > 0            THEN 'AUCUN CORRECTIF DANS CE BULLETIN POUR CETTE VERSION : REDUIRE L EXPOSITION'
         WHEN nb_dans > 0 AND edition = 'XE'
                                        THEN 'XE NE RECOIT AUCUN CORRECTIF (ORACLE) : REDUIRE L EXPOSITION'
         WHEN nb_dans > 0               THEN 'VERIFIER LES CORRECTIFS INSTALLES (OPATCH LSINVENTORY) ; PATCHER S ILS MANQUENT'
         ELSE                                'AUCUNE POUR CE BULLETIN'
       END
FROM   b
ORDER  BY 1;

PROMPT
PROMPT === A FAIRE ==============================================================
PROMPT  1. Correctif : My Oracle Support, document CPU465 (EE et SE2 sous support).
PROMPT  2. En attendant : listener ouvert aux seuls clients de confiance ; port HTTPS et
PROMPT     dispatcher XDB retires s ils ne servent pas. A tester hors production (Oracle).
PROMPT  3. Controler : opatch lsinventory, lsnrctl status. Relancer dans chaque conteneur.
PROMPT ==========================================================================
