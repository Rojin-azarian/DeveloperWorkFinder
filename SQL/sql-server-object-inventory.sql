/*=============================================================================
    SQL SERVER OBJECT INVENTORY SCRIPT
    -----------------------------------------------------------------------
    Purpose : Full inventory of user-created objects across a SQL Server
              environment — database objects, Agent jobs, SSIS packages,
              SSRS reports, and linked servers.
    Usage   : Run sections individually. Sections 8–11 switch database
              context (msdb / SSISDB / ReportServer).
    Notes   : Replace 'USERNAME' placeholders with the login you want
              to filter on, or remove the WHERE clause to see all owners.
=============================================================================*/


/*=============================================================================
    1. DATABASE-LEVEL SUMMARY  (best starting point)
    -----------------------------------------------------------------------
    Counts every user-created object in the current database, grouped by
    type. Gives a quick sense of what lives here before drilling in.
=============================================================================*/
SELECT
    type_desc,
    COUNT(*) AS ObjectCount
FROM sys.objects
WHERE is_ms_shipped = 0
GROUP BY type_desc
ORDER BY ObjectCount DESC;


/*=============================================================================
    2. ALL USER OBJECTS  (procedures, views, functions, triggers, tables...)
    -----------------------------------------------------------------------
    One row per user object with schema, type, and create/modify dates.
    Sorted by most recently modified — useful for spotting recent changes.
=============================================================================*/
SELECT
    DB_NAME()     AS DatabaseName,
    s.name        AS SchemaName,
    o.name        AS ObjectName,
    o.type_desc,
    o.create_date,
    o.modify_date
FROM sys.objects o
INNER JOIN sys.schemas s
    ON o.schema_id = s.schema_id
WHERE o.is_ms_shipped = 0
ORDER BY o.modify_date DESC;


/*=============================================================================
    3. STORED PROCEDURES
    -----------------------------------------------------------------------
    All user stored procedures in the current database, newest changes first.
=============================================================================*/
SELECT
    s.name AS SchemaName,
    p.name AS ProcedureName,
    p.create_date,
    p.modify_date
FROM sys.procedures p
INNER JOIN sys.schemas s
    ON p.schema_id = s.schema_id
ORDER BY p.modify_date DESC;


/*=============================================================================
    4. VIEWS
    -----------------------------------------------------------------------
    All user views in the current database, newest changes first.
=============================================================================*/
SELECT
    s.name AS SchemaName,
    v.name AS ViewName,
    v.create_date,
    v.modify_date
FROM sys.views v
INNER JOIN sys.schemas s
    ON v.schema_id = s.schema_id
ORDER BY v.modify_date DESC;


/*=============================================================================
    5. USER-DEFINED FUNCTIONS
    -----------------------------------------------------------------------
    Covers all UDF flavors:
        FN = scalar function          IF = inline table-valued function
        TF = multi-statement TVF      FS = CLR scalar    FT = CLR TVF
=============================================================================*/
SELECT
    s.name AS SchemaName,
    o.name AS FunctionName,
    o.type_desc,
    o.create_date,
    o.modify_date
FROM sys.objects o
INNER JOIN sys.schemas s
    ON o.schema_id = s.schema_id
WHERE o.type IN ('FN', 'IF', 'TF', 'FS', 'FT')
ORDER BY o.modify_date DESC;


/*=============================================================================
    6. TRIGGERS
    -----------------------------------------------------------------------
    All DML and database-level triggers in the current database.
=============================================================================*/
SELECT
    name,
    create_date,
    modify_date
FROM sys.triggers
ORDER BY modify_date DESC;


/*=============================================================================
    7. TABLES
    -----------------------------------------------------------------------
    All user tables in the current database, newest changes first.
=============================================================================*/
SELECT
    s.name AS SchemaName,
    t.name AS TableName,
    t.create_date,
    t.modify_date
FROM sys.tables t
INNER JOIN sys.schemas s
    ON t.schema_id = s.schema_id
ORDER BY t.modify_date DESC;


/*=============================================================================
    8. OBJECT DEFINITIONS  (source code)
    -----------------------------------------------------------------------
    Pulls the full T-SQL definition of every programmable object
    (procedures, views, functions, triggers) — useful for exporting
    source into version control.
=============================================================================*/
SELECT
    o.type_desc,
    s.name AS SchemaName,
    o.name AS ObjectName,
    m.definition
FROM sys.sql_modules m
INNER JOIN sys.objects o
    ON m.object_id = o.object_id
INNER JOIN sys.schemas s
    ON o.schema_id = s.schema_id
ORDER BY o.name;


/*=============================================================================
    9. SQL SERVER AGENT JOBS  (msdb)
    -----------------------------------------------------------------------
    9a. Jobs owned by a specific login — replace 'USERNAME' or remove
        the WHERE clause to list all jobs.
    9b. Job steps, including the subsystem (T-SQL, SSIS, CmdExec, etc.)
        and the actual command each step runs.
=============================================================================*/
USE msdb;
GO

-- 9a. Jobs
SELECT
    j.name                     AS JobName,
    SUSER_SNAME(j.owner_sid)   AS JobOwner,
    j.date_created,
    j.date_modified,
    j.enabled
FROM dbo.sysjobs j
WHERE SUSER_SNAME(j.owner_sid) IN ('USERNAME')   -- <-- edit or remove
ORDER BY j.date_modified DESC;

-- 9b. Job steps
SELECT
    j.name AS JobName,
    js.step_id,
    js.step_name,
    js.subsystem,
    js.command
FROM dbo.sysjobsteps js
INNER JOIN dbo.sysjobs j
    ON js.job_id = j.job_id
WHERE SUSER_SNAME(j.owner_sid) IN ('USERNAME')   -- <-- edit or remove
ORDER BY j.name, js.step_id;


/*=============================================================================
    10. SSIS PACKAGES
    -----------------------------------------------------------------------
    10a. Legacy / package-deployment model — packages stored in msdb.
    10b. Project-deployment model — packages stored in the SSISDB catalog,
         shown with their folder and project hierarchy.
=============================================================================*/

-- 10a. msdb-stored packages (legacy deployment)
USE msdb;
GO

SELECT
    name,
    description,
    createdate,
    ownersid
FROM dbo.sysssispackages
ORDER BY createdate DESC;

-- 10b. SSISDB catalog packages (project deployment)
USE SSISDB;
GO

SELECT
    f.name   AS FolderName,
    p.name   AS ProjectName,
    pkg.name AS PackageName
FROM catalog.packages pkg
INNER JOIN catalog.projects p
    ON pkg.project_id = p.project_id
INNER JOIN catalog.folders f
    ON p.folder_id = f.folder_id
ORDER BY f.name, p.name, pkg.name;


/*=============================================================================
    11. SSRS REPORTS  (ReportServer)
    -----------------------------------------------------------------------
    Type = 2 filters the Catalog to reports only (excludes folders,
    data sources, etc.). Joined to dbo.Users to resolve the creator's
    login from CreatedByID.
=============================================================================*/
USE ReportServer;
GO

SELECT
    c.Name,
    c.Path,
    u.UserName   AS CreatedBy,
    c.CreationDate,
    c.ModifiedDate,
    c.ModifiedByID
FROM dbo.Catalog c
LEFT JOIN dbo.Users u
    ON c.CreatedByID = u.UserID
WHERE c.Type = 2
ORDER BY c.ModifiedDate DESC;


/*=============================================================================
    12. LINKED SERVERS
    -----------------------------------------------------------------------
    Server-level: all configured linked servers and their data sources.
=============================================================================*/
SELECT
    name,
    product,
    data_source
FROM sys.servers
WHERE is_linked = 1;


/*=============================================================================
    APPENDIX: SINGLE COMBINED QUERY  (optional)
    -----------------------------------------------------------------------
    One query over all user objects, limited to those modified in the
    last 5 years. Adjust the DATEADD window as needed.
=============================================================================*/
-- SELECT
--     DB_NAME()  AS DatabaseName,
--     o.type_desc,
--     s.name     AS SchemaName,
--     o.name     AS ObjectName,
--     o.create_date,
--     o.modify_date
-- FROM sys.objects o
-- INNER JOIN sys.schemas s
--     ON o.schema_id = s.schema_id
-- WHERE o.is_ms_shipped = 0
--   AND o.modify_date >= DATEADD(YEAR, -5, GETDATE())
-- ORDER BY o.modify_date DESC;
