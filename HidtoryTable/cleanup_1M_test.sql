USE DemoHistoryTable;
GO

/*
Test de clean up de la table dbo.History avec 1 000 000 de lignes.
Prérequis:
1) Exécuter HidtoryTable/setup.sql
2) Vérifier que dbo.usp_PurgeHistory existe
*/

IF DB_ID('DemoHistoryTable') IS NULL
BEGIN
    RAISERROR('La base DemoHistoryTable est introuvable. Exécutez setup.sql.', 16, 1);
    RETURN;
END;

IF OBJECT_ID('dbo.usp_PurgeHistory', 'P') IS NULL
BEGIN
    RAISERROR('La procédure dbo.usp_PurgeHistory est introuvable. Exécutez setup.sql.', 16, 1);
    RETURN;
END;
GO

PRINT '--- PREPARATION ---';
TRUNCATE TABLE dbo.[History];
GO

PRINT '--- INSERTION DE 1 000 000 DE LIGNES ---';
DECLARE @InsertStart DATETIME2(3) = SYSDATETIME();

;WITH
    N
    AS
    (
        SELECT
            TOP (1000000)
            ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS Num
        FROM
            sys.all_objects a
    CROSS JOIN sys.all_objects b
    )
INSERT INTO dbo.[History]
    (TableName, KeyValue, Operation, ChangeDate, ChangedBy, HostName, OldRowXml, NewRowXml)
SELECT
    'dbo.[Order]' AS TableName
    ,CONCAT('OrderId=', Num) AS KeyValue
    ,CASE WHEN Num % 2 = 0 THEN 'U' ELSE 'I' END AS Operation
    ,CASE
        WHEN Num <= 800000 THEN DATEADD(DAY, -120, GETDATE())
        ELSE DATEADD(DAY, -10, GETDATE())
    END AS ChangeDate
    ,SUSER_SNAME() AS ChangedBy
    ,HOST_NAME() AS HostName
    ,NULL AS OldRowXml
    ,NULL AS NewRowXml
FROM
    N;

DECLARE @InsertMs INT = DATEDIFF(MILLISECOND, @InsertStart, SYSDATETIME());
PRINT 'Insertion terminee en ' + CAST(@InsertMs AS VARCHAR(20)) + ' ms.';
GO

PRINT '--- ETAT AVANT PURGE ---';
SELECT
    COUNT(*) AS TotalRows
    ,SUM(CASE WHEN ChangeDate < DATEADD(DAY, -90, GETDATE()) THEN 1 ELSE 0 END) AS RowsOlderThan90Days
    ,SUM(CASE WHEN ChangeDate >= DATEADD(DAY, -90, GETDATE()) THEN 1 ELSE 0 END) AS RowsKeptByRetention
FROM
    dbo.[History];
GO

PRINT '--- PURGE (Retention = 90 jours, BatchSize = 10000) ---';
DECLARE @PurgeStart DATETIME2(3) = SYSDATETIME();

EXEC dbo.usp_PurgeHistory
    @TableName = 'dbo.[Order]',
    @RetentionDays = 90,
    @BatchSize = 10000;

DECLARE @PurgeMs INT = DATEDIFF(MILLISECOND, @PurgeStart, SYSDATETIME());
PRINT 'Purge terminee en ' + CAST(@PurgeMs AS VARCHAR(20)) + ' ms.';
GO

PRINT '--- ETAT APRES PURGE ---';
SELECT
    COUNT(*) AS TotalRowsAfterPurge
    ,SUM(CASE WHEN ChangeDate < DATEADD(DAY, -90, GETDATE()) THEN 1 ELSE 0 END) AS RowsStillOlderThan90Days
    ,SUM(CASE WHEN ChangeDate >= DATEADD(DAY, -90, GETDATE()) THEN 1 ELSE 0 END) AS RowsWithinRetention
FROM
    dbo.[History];
GO

PRINT '--- CONTROLE ATTENDU ---';
PRINT 'Attendu: 800000 supprimees, 200000 conservees.';

SELECT
    COUNT(*) AS RemainingRows
    ,MIN(ChangeDate) AS MinChangeDate
    ,MAX(ChangeDate) AS MaxChangeDate
FROM
    dbo.[History];
GO