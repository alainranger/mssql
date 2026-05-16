USE DemoBusinessDayDb;
GO

SELECT
    HolidayDate
    ,Label
FROM
    dbo.Holiday
ORDER BY HolidayDate;
GO

DECLARE @Cases TABLE
(
    Scenario NVARCHAR(100) NOT NULL
    ,StartDate DATE NOT NULL
    ,BusinessDayOffset INT NOT NULL
);

INSERT INTO @Cases
    (Scenario, StartDate, BusinessDayOffset)
VALUES
    (N'Date ouvrable + 3 jours ouvrables' ,'2026-05-13' ,3)
	,(N'Départ un samedi + 0 jour' ,'2026-05-16' ,0)
	,(N'Départ un jour férié + 1 jour ouvrable' ,'2026-05-14' ,1)
	,(N'Recul de 2 jours ouvrables' ,'2026-05-18' ,-2)
	,(N'Passage sur Noël' ,'2026-12-24' ,2);

SELECT
    c.Scenario
    ,c.StartDate
    ,IsStartBusinessDay = dbo.IsBusinessDay(c.StartDate)
    ,c.BusinessDayOffset
    ,ResultDate = dbo.AddBusinessDays(c.StartDate, c.BusinessDayOffset)
    ,IsResultBusinessDay = dbo.IsBusinessDay(dbo.AddBusinessDays(c.StartDate, c.BusinessDayOffset))
FROM
    @Cases AS c
ORDER BY c.StartDate;
GO

DECLARE @Orders TABLE
(
    OrderId INT NOT NULL PRIMARY KEY
    ,Scenario NVARCHAR(100) NOT NULL
    ,OrderDateTime DATETIME2 NOT NULL
    ,SlaBusinessHours INT NOT NULL
);

INSERT INTO @Orders
    (OrderId, Scenario, OrderDateTime, SlaBusinessHours)
VALUES
    (1 ,N'Vendredi 10:00 + 1 jour ouvré (9h)' ,'2026-05-15T10:00:00' ,9)
    ,(2 ,N'Vendredi 10:00 + 24 heures ouvrées (08h-17h)' ,'2026-05-15T10:00:00' ,24)
    ,(3 ,N'Mercredi 16:00 avant Ascension + 1 jour ouvré (9h)' ,'2026-05-13T16:00:00' ,9)
    ,(4 ,N'Vendredi 18:00 (hors horaire) + 1 jour ouvré (9h)' ,'2026-05-15T18:00:00' ,9);

SELECT
    o.OrderId
    ,o.Scenario
    ,o.OrderDateTime
    ,o.SlaBusinessHours
    ,ProcessedAt = dbo.AddBusinessHours(o.OrderDateTime, o.SlaBusinessHours)
FROM
    @Orders AS o
ORDER BY o.OrderId;
GO

SELECT
    Example = N'Commande vendredi 10:00, traitée en 1 jour ouvré (9h)'
    ,OrderDateTime = CAST('2026-05-15T10:00:00' AS DATETIME2)
    ,ProcessedAt = dbo.AddBusinessHours('2026-05-15T10:00:00', 9)
    ,Commentaire = N'Avec une plage 08:00-17:00, 1 jour ouvré = 9h. Le vendredi 10:00 est donc traité le lundi 10:00.';
GO

;WITH
    CalendarWindow
    AS
    (
                    SELECT
                CAST('2026-05-12' AS DATE) AS CalendarDate
        UNION ALL
            SELECT
                DATEADD(DAY, 1, CalendarDate)
            FROM
                CalendarWindow
            WHERE CalendarDate < '2026-05-20'
    )
SELECT
    CalendarDate
    ,IsBusinessDay = dbo.IsBusinessDay(CalendarDate)
    ,HolidayLabel = h.Label
FROM
    CalendarWindow AS cw
    LEFT JOIN dbo.Holiday AS h
    ON h.HolidayDate = cw.CalendarDate
OPTION
(MAXRECURSION
100);
GO
