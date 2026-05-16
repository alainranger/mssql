-- Créer la base et se placer dessus
IF DB_ID('DemoHistoryTable') IS NULL
    CREATE DATABASE DemoHistoryTable;
GO
USE DemoHistoryTable;
GO

-- Nettoyage si relance
IF OBJECT_ID('dbo.History', 'U') IS NOT NULL DROP TABLE dbo.History;
IF OBJECT_ID('dbo.[Order]', 'U') IS NOT NULL DROP TABLE dbo.[Order];
IF OBJECT_ID('dbo.trig_Order_AuditXml', 'TR') IS NOT NULL DROP TRIGGER dbo.trig_Order_AuditXml;


GO

CREATE TABLE dbo.[Order]
(
    OrderId INT NOT NULL PRIMARY KEY
    ,Desccription NVARCHAR(255) NOT NULL
    ,InvoiceId INT NULL
    ,TotalAmount DECIMAL(18,2) NOT NULL
    ,OrderDateTime DATETIME2 NOT NULL
    ,[Status] NVARCHAR(20) NOT NULL
    ,CreatedBy NVARCHAR(100) NOT NULL 
    ,CreatedAt DATETIME2 NOT NULL
    ,UpdatedBy NVARCHAR(100) NULL
    ,UpdatedAt DATETIME2 NULL
);

CREATE TABLE [dbo].[History]
(
    AuditId BIGINT IDENTITY PRIMARY KEY
    ,TableName SYSNAME NOT NULL
    ,KeyValue NVARCHAR(400) NULL
    -- ex: 'OrderId=123'
    ,Operation CHAR(1) NOT NULL
    -- 'I' ou 'U'
    ,ChangeDate DATETIME NOT NULL DEFAULT(GETDATE())
    ,ChangedBy SYSNAME NOT NULL
    ,HostName NVARCHAR(128) NULL
    ,OldRowXml XML NULL
    -- snapshot "avant"
    ,NewRowXml XML NULL
    -- snapshot "après"
)
GO

CREATE TRIGGER [dbo].[trig_Order_AuditXml]
ON [dbo].[Order]
AFTER INSERT, UPDATE
AS
    BEGIN
    SET NOCOUNT ON;

    DECLARE @login SYSNAME = SUSER_SNAME();
    DECLARE @host NVARCHAR(128) = HOST_NAME();

    INSERT INTO [dbo].[History]
        ([TableName], [KeyValue], [Operation], [ChangeDate], [ChangedBy], [HostName], [OldRowXml], [NewRowXml])
    SELECT
        'dbo.[Order]'
        ,'OrderId=' + CONVERT(NVARCHAR(50), [i].[OrderId])
        ,CASE
            WHEN [d].[OrderId] IS NULL THEN 'I'
            ELSE 'U'
        END
        ,GETDATE()
        ,@login
        ,@host
        ,CASE
            WHEN [d].[OrderId] IS NULL THEN NULL
            ELSE (SELECT
            [d].*
        FOR XML PATH('row'), TYPE)
        END
        ,(SELECT
            [i].*
        FOR XML PATH('row'), TYPE)
    FROM
        [Inserted] AS [i]
        LEFT JOIN [Deleted] AS [d] ON [d].[OrderId] = [i].[OrderId];
END
 GO
GO

-- ============================================================
-- Procédure de nettoyage des vieilles données d'historique
-- ============================================================
-- Paramètres :
--   @TableName   : nom de la table source filtrée (NULL = toutes)
--   @RetentionDays : nombre de jours à conserver
--   @BatchSize   : nombre max d'enregistrements supprimés par batch
-- ============================================================
IF OBJECT_ID('dbo.usp_PurgeHistory', 'P') IS NOT NULL
    DROP PROCEDURE dbo.usp_PurgeHistory;
GO

CREATE PROCEDURE dbo.usp_PurgeHistory
    @TableName     SYSNAME  = NULL
    ,@RetentionDays INT      = 90
    ,@BatchSize     INT      = 1000
AS
BEGIN
    SET NOCOUNT ON;

    -- Validation des paramètres
    IF @RetentionDays < 1
    BEGIN
        RAISERROR('@RetentionDays doit être >= 1.', 16, 1);
        RETURN;
    END
    IF @BatchSize < 1
    BEGIN
        RAISERROR('@BatchSize doit être >= 1.', 16, 1);
        RETURN;
    END

    DECLARE @CutoffDate  DATETIME      = DATEADD(DAY, -@RetentionDays, GETDATE());
    DECLARE @TotalDeleted INT          = 0;
    DECLARE @BatchDeleted INT          = 0;
    DECLARE @StartTime   DATETIME      = GETDATE();

    PRINT 'Début du nettoyage — seuil : ' + CONVERT(VARCHAR(30), @CutoffDate, 120);

    -- Suppression par batch pour éviter de bloquer le log
    BEGIN TRY
        WHILE 1 = 1
        BEGIN
        DELETE TOP (@BatchSize)
            FROM dbo.[History]
            WHERE ChangeDate < @CutoffDate
            AND (@TableName IS NULL OR TableName = @TableName);

        SET @BatchDeleted = @@ROWCOUNT;
        SET @TotalDeleted = @TotalDeleted + @BatchDeleted;

        -- Sortir quand il n'y a plus rien à supprimer
        IF @BatchDeleted = 0
                BREAK;
    END
    END TRY
    BEGIN CATCH
        DECLARE @ErrMsg  NVARCHAR(4000) = ERROR_MESSAGE();
        DECLARE @ErrSev  INT            = ERROR_SEVERITY();
        RAISERROR(@ErrMsg, @ErrSev, 1);
        RETURN;
    END CATCH

    PRINT 'Nettoyage terminé — '
        + CONVERT(VARCHAR(10), @TotalDeleted) + ' enregistrement(s) supprimé(s)'
        + ' en ' + CONVERT(VARCHAR(10), DATEDIFF(MILLISECOND, @StartTime, GETDATE())) + ' ms.';
END
GO