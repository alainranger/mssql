-- Créer la base et se placer dessus
IF DB_ID('DemoBusinessDayDb') IS NULL
    CREATE DATABASE DemoBusinessDayDb;
GO
USE DemoBusinessDayDb;
GO

-- Nettoyage si relance
IF OBJECT_ID('dbo.PopulateHoliday', 'P') IS NOT NULL DROP PROCEDURE dbo.PopulateHoliday;
IF OBJECT_ID('dbo.AddBusinessHours', 'FN') IS NOT NULL DROP FUNCTION dbo.AddBusinessHours;
IF OBJECT_ID('dbo.AddBusinessDays', 'FN') IS NOT NULL DROP FUNCTION dbo.AddBusinessDays;
IF OBJECT_ID('dbo.IsBusinessDay', 'FN') IS NOT NULL DROP FUNCTION dbo.IsBusinessDay;
IF OBJECT_ID('dbo.Holiday', 'U') IS NOT NULL DROP TABLE dbo.Holiday;
GO

CREATE TABLE dbo.Holiday
(
    HolidayDate DATE NOT NULL PRIMARY KEY
    ,Label NVARCHAR(100) NOT NULL
);
GO

CREATE PROCEDURE dbo.PopulateHoliday
    (
    @StartYear INT
    ,@EndYear INT
)
AS
BEGIN
    SET NOCOUNT ON;

    IF @StartYear IS NULL OR @EndYear IS NULL OR @StartYear > @EndYear
        THROW 50001, 'Plage d''annees invalide.', 1;

    DELETE FROM dbo.Holiday
    WHERE YEAR(HolidayDate) BETWEEN @StartYear AND @EndYear;

    ;WITH
        Years
        AS
        (
                            SELECT
                    @StartYear AS [Year]
            UNION ALL
                SELECT
                    [Year] + 1
                FROM
                    Years
                WHERE [Year] < @EndYear
        )
        ,EasterCalc
        AS
        (
            SELECT
                y.[Year]
                ,a = y.[Year] % 19
                ,b = y.[Year] / 100
                ,c = y.[Year] % 100
            FROM
                Years AS y
        )
        ,EasterCalc2
        AS
        (
            SELECT
                ec.[Year]
                ,ec.a
                ,ec.b
                ,ec.c
                ,d = ec.b / 4
                ,e = ec.b % 4
                ,f = (ec.b + 8) / 25
                ,g = (ec.b - ((ec.b + 8) / 25) + 1) / 3
            FROM
                EasterCalc AS ec
        )
        ,EasterCalc3
        AS
        (
            SELECT
                ec2.[Year]
                ,ec2.a
                ,ec2.b
                ,ec2.c
                ,ec2.d
                ,ec2.e
                ,h = (19 * ec2.a + ec2.b - ec2.d - ec2.g + 15) % 30
                ,i = ec2.c / 4
                ,k = ec2.c % 4
            FROM
                EasterCalc2 AS ec2
        )
        ,EasterSunday
        AS
        (
            SELECT
                ec3.[Year]
                ,EasterDate = DATEFROMPARTS
                (
                    ec3.[Year],
                    (ec3.h + ((32 + 2 * ec3.e + 2 * ec3.i - ec3.h - ec3.k) % 7) - 7 * ((ec3.a + 11 * ec3.h + 22 * ((32 + 2 * ec3.e + 2 * ec3.i - ec3.h - ec3.k) % 7)) / 451) + 114) / 31,
                    ((ec3.h + ((32 + 2 * ec3.e + 2 * ec3.i - ec3.h - ec3.k) % 7) - 7 * ((ec3.a + 11 * ec3.h + 22 * ((32 + 2 * ec3.e + 2 * ec3.i - ec3.h - ec3.k) % 7)) / 451) + 114) % 31) + 1
                )
            FROM
                EasterCalc3 AS ec3
        )
    INSERT INTO dbo.Holiday
        (HolidayDate, Label)
                                        SELECT
            DATEFROMPARTS(y.[Year], 1, 1)
            ,N'Jour de l''an'
        FROM
            Years AS y
    UNION ALL
        SELECT
            DATEFROMPARTS(y.[Year], 5, 1)
            ,N'Fete du Travail'
        FROM
            Years AS y
    UNION ALL
        SELECT
            DATEFROMPARTS(y.[Year], 5, 8)
            ,N'Victoire 1945'
        FROM
            Years AS y
    UNION ALL
        SELECT
            DATEFROMPARTS(y.[Year], 7, 14)
            ,N'Fete nationale'
        FROM
            Years AS y
    UNION ALL
        SELECT
            DATEFROMPARTS(y.[Year], 11, 11)
            ,N'Armistice'
        FROM
            Years AS y
    UNION ALL
        SELECT
            DATEFROMPARTS(y.[Year], 12, 25)
            ,N'Noel'
        FROM
            Years AS y
    UNION ALL
        SELECT
            DATEADD(DAY, 1, es.EasterDate)
            ,N'Lundi de Paques'
        FROM
            EasterSunday AS es
    UNION ALL
        SELECT
            DATEADD(DAY, 39, es.EasterDate)
            ,N'Ascension'
        FROM
            EasterSunday AS es
    UNION ALL
        SELECT
            DATEADD(DAY, 50, es.EasterDate)
            ,N'Lundi de Pentecote'
        FROM
            EasterSunday AS es
    OPTION
    (MAXRECURSION
    32767);
END;
GO

EXEC dbo.PopulateHoliday
    @StartYear = 2025,
    @EndYear = 2030;
GO

CREATE FUNCTION dbo.IsBusinessDay
(
    @InputDate DATE
)
RETURNS BIT
AS
BEGIN
    DECLARE @weekdayIndex INT;

    -- 1900-01-01 est un lundi, ce calcul évite toute dépendance à DATEFIRST.
    SET @weekdayIndex = ((DATEDIFF(DAY, '19000101', @InputDate) % 7) + 7) % 7;

    IF @weekdayIndex IN (5, 6)
        RETURN 0;

    IF EXISTS
    (
        SELECT
        1
    FROM
        dbo.Holiday AS h
    WHERE h.HolidayDate = @InputDate
    )
        RETURN 0;

    RETURN 1;
END;
GO

CREATE FUNCTION dbo.AddBusinessDays
(
    @StartDate DATE,
    @Offset INT
)
RETURNS DATE
AS
BEGIN
    DECLARE @currentDate DATE = @StartDate;
    DECLARE @remaining INT = ABS(@Offset);
    DECLARE @direction INT = CASE WHEN @Offset < 0 THEN -1 ELSE 1 END;

    IF @remaining = 0
    BEGIN
        WHILE dbo.IsBusinessDay(@currentDate) = 0
            SET @currentDate = DATEADD(DAY, 1, @currentDate);

        RETURN @currentDate;
    END;

    WHILE @remaining > 0
    BEGIN
        SET @currentDate = DATEADD(DAY, @direction, @currentDate);

        IF dbo.IsBusinessDay(@currentDate) = 1
            SET @remaining -= 1;
    END;

    RETURN @currentDate;
END;
GO

CREATE FUNCTION dbo.AddBusinessHours
(
    @StartDateTime DATETIME2,
    @BusinessHours INT
)
RETURNS DATETIME2
AS
BEGIN
    DECLARE @workDayStart TIME(0) = '08:00:00';
    DECLARE @workDayEnd TIME(0) = '17:00:00';
    DECLARE @currentDateTime DATETIME2 = @StartDateTime;
    DECLARE @currentDate DATE;
    DECLARE @dayStart DATETIME2;
    DECLARE @dayEnd DATETIME2;
    DECLARE @remainingMinutes INT;
    DECLARE @minutesAvailable INT;

    IF @BusinessHours < 0
        RETURN NULL;

    SET @remainingMinutes = @BusinessHours * 60;

    -- Normalise l'horodatage dans la prochaine plage ouvrable [08:00 - 17:00].
    WHILE 1 = 1
    BEGIN
        SET @currentDate = CAST(@currentDateTime AS DATE);

        IF dbo.IsBusinessDay(@currentDate) = 0
        BEGIN
            SET @currentDate = dbo.AddBusinessDays(@currentDate, 1);
            SET @currentDateTime = CAST(@currentDate AS DATETIME2);
            CONTINUE;
        END;

        SET @dayStart = DATEADD(MINUTE, DATEDIFF(MINUTE, CAST('00:00:00' AS TIME), @workDayStart), CAST(@currentDate AS DATETIME2));
        SET @dayEnd = DATEADD(MINUTE, DATEDIFF(MINUTE, CAST('00:00:00' AS TIME), @workDayEnd), CAST(@currentDate AS DATETIME2));

        IF @currentDateTime < @dayStart
            SET @currentDateTime = @dayStart;

        IF @currentDateTime >= @dayEnd
        BEGIN
            SET @currentDate = dbo.AddBusinessDays(@currentDate, 1);
            SET @currentDateTime = CAST(@currentDate AS DATETIME2);
            CONTINUE;
        END;

        BREAK;
    END;

    IF @remainingMinutes = 0
        RETURN @currentDateTime;

    WHILE @remainingMinutes > 0
    BEGIN
        SET @currentDate = CAST(@currentDateTime AS DATE);
        SET @dayEnd = DATEADD(MINUTE, DATEDIFF(MINUTE, CAST('00:00:00' AS TIME), @workDayEnd), CAST(@currentDate AS DATETIME2));
        SET @minutesAvailable = DATEDIFF(MINUTE, @currentDateTime, @dayEnd);

        IF @remainingMinutes <= @minutesAvailable
            RETURN DATEADD(MINUTE, @remainingMinutes, @currentDateTime);

        SET @remainingMinutes -= @minutesAvailable;
        SET @currentDate = dbo.AddBusinessDays(@currentDate, 1);
        SET @currentDateTime = DATEADD(MINUTE, DATEDIFF(MINUTE, CAST('00:00:00' AS TIME), @workDayStart), CAST(@currentDate AS DATETIME2));
    END;

    RETURN @currentDateTime;
END;
GO