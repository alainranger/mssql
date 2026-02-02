-- Créer la base et se placer dessus
IF DB_ID('DemoMergeDb') IS NULL
    CREATE DATABASE DemoMergeDb;
GO
USE DemoMergeDb;
GO

-- Nettoyage si relance
IF OBJECT_ID('dbo.Clients', 'U') IS NOT NULL DROP TABLE dbo.Clients;
IF OBJECT_ID('dbo.ClientsStaging', 'U') IS NOT NULL DROP TABLE dbo.ClientsStaging;
GO

-- Table cible
CREATE TABLE dbo.Clients
(
    ClientId INT NOT NULL PRIMARY KEY
    ,Nom NVARCHAR(50) NOT NULL
    ,Email NVARCHAR(100) NOT NULL
    ,DateMaj DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()
);

-- Table de staging (par ex. issue d'un import)
CREATE TABLE dbo.ClientsStaging
(
    ClientId INT NOT NULL
    ,Nom NVARCHAR(50) NOT NULL
    ,Email NVARCHAR(100) NOT NULL
);

-- Jeu de données de staging
INSERT INTO dbo.ClientsStaging
    (ClientId, Nom, Email)
VALUES
    (1 ,N'Dupont' ,N'dupont@example.com')
    ,(2 ,N'Durand' ,N'durand@example.com')
    ,(3 ,N'Martin' ,N'martin@example.com');

-- Jeu initial dans la cible
INSERT INTO dbo.Clients
    (ClientId, Nom, Email)
VALUES
    (2 ,N'Durand' ,N'old_durand@example.com'); -- email obsolète pour montrer la mise à jour

-- delete ClientsStaging where ClientId = 1;