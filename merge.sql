SELECT * FROM dbo.Clients ORDER BY ClientId;

-- MERGE : met à jour les lignes existantes, insère les nouvelles
MERGE dbo.Clients AS cible
USING dbo.ClientsStaging AS src
    ON cible.ClientId = src.ClientId
WHEN MATCHED THEN
    UPDATE SET
        cible.Nom     = src.Nom,
        cible.Email   = src.Email,
        cible.DateMaj = SYSUTCDATETIME()
WHEN NOT MATCHED BY TARGET THEN
    INSERT (ClientId, Nom, Email, DateMaj)
    VALUES (src.ClientId, src.Nom, src.Email, SYSUTCDATETIME())
WHEN NOT MATCHED BY SOURCE THEN
    -- Optionnel : marquer comme supprimé ou archiver ; ici on ne fait rien
    DELETE; -- à commenter si vous ne voulez pas supprimer les lignes absentes du staging
OUTPUT deleted.*,
        $action,
        inserted.*
    INTO #MyTempTable;
-- Vérifier le résultat
SELECT * FROM dbo.Clients ORDER BY ClientId;
