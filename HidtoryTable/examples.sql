USE DemoHistoryTable;
GO

-- ============================================================
-- TESTS DU SYSTÈME D'HISTORIQUE
-- Exécuter après setup.sql
-- ============================================================

-- Nettoyage avant les tests
DELETE FROM dbo.[Order];
DELETE FROM dbo.[History];
GO

-- ------------------------------------------------------------
-- TEST 1 : INSERT simple → doit créer une entrée 'I'
-- ------------------------------------------------------------
PRINT '--- TEST 1 : INSERT ---';

INSERT INTO dbo.[Order]
    (OrderId, Desccription, InvoiceId, TotalAmount, OrderDateTime, [Status], CreatedBy, CreatedAt)
VALUES
    (1 ,'Commande initiale' ,NULL ,150.00 ,GETDATE() ,'Pending' ,'alice' ,GETDATE());

SELECT
    AuditId
    ,TableName
    ,KeyValue
    ,Operation  -- Attendu : 'I'
    ,ChangeDate
    ,ChangedBy
    ,OldRowXml  -- Attendu : NULL
    ,NewRowXml
-- Attendu : snapshot de la ligne insérée
FROM
    dbo.[History]
WHERE KeyValue = 'OrderId=1';
GO

-- ------------------------------------------------------------
-- TEST 2 : UPDATE d'un champ → doit créer une entrée 'U'
--          OldRowXml ≠ NewRowXml
-- ------------------------------------------------------------
PRINT '--- TEST 2 : UPDATE ---';

UPDATE dbo.[Order]
SET [Status] = 'Confirmed', UpdatedBy = 'bob', UpdatedAt = GETDATE()
WHERE OrderId = 1;

SELECT
    Operation       -- Attendu : 'U'
    ,OldRowXml      -- Attendu : Status = 'Pending'
    ,NewRowXml
-- Attendu : Status = 'Confirmed'
FROM
    dbo.[History]
WHERE KeyValue = 'OrderId=1'
ORDER BY AuditId DESC;
GO

-- Vérification textuelle des valeurs XML
SELECT
    AuditId
    ,Operation
    ,OldRowXml.value('(row/Status)[1]', 'NVARCHAR(20)')   AS OldStatus
    ,NewRowXml.value('(row/Status)[1]', 'NVARCHAR(20)')   AS NewStatus
    ,OldRowXml.value('(row/TotalAmount)[1]', 'DECIMAL(18,2)') AS OldAmount
    ,NewRowXml.value('(row/TotalAmount)[1]', 'DECIMAL(18,2)') AS NewAmount
FROM
    dbo.[History]
WHERE KeyValue = 'OrderId=1'
ORDER BY AuditId;
GO

-- ------------------------------------------------------------
-- TEST 3 : Plusieurs UPDATE successifs → historique complet
-- ------------------------------------------------------------
PRINT '--- TEST 3 : Historique complet ---';

UPDATE dbo.[Order] SET TotalAmount = 200.00, UpdatedBy = 'carol', UpdatedAt = GETDATE() WHERE OrderId = 1;
UPDATE dbo.[Order] SET [Status]    = 'Shipped', UpdatedBy = 'dave',  UpdatedAt = GETDATE() WHERE OrderId = 1;
UPDATE dbo.[Order] SET TotalAmount = 250.00, [Status] = 'Delivered', UpdatedBy = 'eve', UpdatedAt = GETDATE() WHERE OrderId = 1;

SELECT
    AuditId
    ,Operation
    ,ChangedBy
    ,OldRowXml.value('(row/Status)[1]',     'NVARCHAR(20)')    AS OldStatus
    ,NewRowXml.value('(row/Status)[1]',     'NVARCHAR(20)')    AS NewStatus
    ,OldRowXml.value('(row/TotalAmount)[1]','DECIMAL(18,2)')   AS OldAmount
    ,NewRowXml.value('(row/TotalAmount)[1]','DECIMAL(18,2)')   AS NewAmount
FROM
    dbo.[History]
WHERE KeyValue = 'OrderId=1'
ORDER BY AuditId;
GO

-- ------------------------------------------------------------
-- TEST 4 : INSERT multiple en une seule instruction
--          → une ligne d'historique par ligne insérée
-- ------------------------------------------------------------
PRINT '--- TEST 4 : INSERT multiple ---';

INSERT INTO dbo.[Order]
    (OrderId, Desccription, InvoiceId, TotalAmount, OrderDateTime, [Status], CreatedBy, CreatedAt)
VALUES
    (2 ,'Commande A' ,10 ,99.99 ,GETDATE() ,'Pending' ,'frank' ,GETDATE())
    ,(3 ,'Commande B' ,11 ,399.00 ,GETDATE() ,'Pending' ,'grace' ,GETDATE());

SELECT
    KeyValue
    ,Operation   -- Attendu : 'I' pour les deux lignes
    ,ChangedBy
    ,NewRowXml.value('(row/Desccription)[1]', 'NVARCHAR(255)') AS Description
FROM
    dbo.[History]
WHERE KeyValue IN ('OrderId=2', 'OrderId=3')
ORDER BY AuditId;
GO

-- ------------------------------------------------------------
-- TEST 5 : Résumé global de la table History
-- ------------------------------------------------------------
PRINT '--- TEST 5 : Résumé global ---';

SELECT
    Operation
    ,COUNT(*) AS NbEnregistrements
FROM
    dbo.[History]
GROUP BY Operation;
-- Attendu : I=3, U=4 (1 insert + 3 updates sur OrderId=1 + 2 inserts)

SELECT
    *
FROM
    dbo.[History]
ORDER BY AuditId;
GO

-- ============================================================
-- TESTS usp_PurgeHistory
-- ============================================================

-- Injecter des enregistrements artificiellement vieux
-- pour pouvoir tester la suppression
UPDATE dbo.[History]
    SET ChangeDate = DATEADD(DAY, -120, GETDATE())
    WHERE KeyValue IN ('OrderId=2', 'OrderId=3');

UPDATE dbo.[History]
    SET ChangeDate = DATEADD(DAY, -45, GETDATE())
    WHERE KeyValue = 'OrderId=1' AND Operation = 'I';
    GO

-- Vérification avant purge
PRINT '--- Avant purge ---';
SELECT
    KeyValue
        ,Operation
        ,ChangeDate
        ,DATEDIFF(DAY, ChangeDate, GETDATE()) AS AgeDays
FROM
    dbo.[History]
ORDER BY AuditId;
    GO

-- ------------------------------------------------------------
-- TEST 6 : Validation — paramètre invalide
-- Attendu : RAISERROR
-- ------------------------------------------------------------
PRINT '--- TEST 6 : Paramètre invalide ---';
EXEC dbo.usp_PurgeHistory @RetentionDays = 0;
    GO

-- ------------------------------------------------------------
-- TEST 7 : Purge ciblée sur une table, batch de 2
--          Supprime uniquement les lignes de OrderId=2 et OrderId=3
--          (âge > 90 jours) en batches de 2
-- Attendu : 2 suppressions, lignes OrderId=1 conservées
-- ------------------------------------------------------------
PRINT '--- TEST 7 : Purge ciblée, BatchSize=2 ---';
EXEC dbo.usp_PurgeHistory
        @TableName     = 'dbo.[Order]'
        ,@RetentionDays = 90
        ,@BatchSize     = 2;

SELECT
    KeyValue
        ,Operation
        ,ChangeDate
FROM
    dbo.[History]
ORDER BY AuditId;
    -- Attendu : seules les lignes OrderId=1 subsistent
    GO

-- ------------------------------------------------------------
-- TEST 8 : Purge globale (toutes les tables)
--          Supprime ce qui reste > 30 jours (OrderId=1 INSERT, ~45j)
-- Attendu : la ligne INSERT de OrderId=1 disparaît
-- ------------------------------------------------------------
PRINT '--- TEST 8 : Purge globale, rétention 30 jours ---';
EXEC dbo.usp_PurgeHistory
        @TableName     = NULL
        ,@RetentionDays = 30
        ,@BatchSize     = 500;

SELECT
    KeyValue
        ,Operation
        ,ChangeDate
FROM
    dbo.[History]
ORDER BY AuditId;
    -- Attendu : uniquement les UPDATE récents de OrderId=1
    GO

-- ------------------------------------------------------------
-- TEST 9 : Purge sans rien à supprimer (idempotent)
-- Attendu : 0 suppression, pas d'erreur
-- ------------------------------------------------------------
PRINT '--- TEST 9 : Rien à supprimer ---';
EXEC dbo.usp_PurgeHistory
        @RetentionDays = 1
        ,@BatchSize     = 1000;
    GO
