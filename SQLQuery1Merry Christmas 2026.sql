SET NOCOUNT ON;

DECLARE @height INT = 8;      -- change this to make the tree taller
DECLARE @i INT = 1;

PRINT REPLICATE(' ', @height + 1) + '*';    -- star on top

WHILE @i <= @height
BEGIN
    PRINT REPLICATE(' ', @height - @i + 1) + REPLICATE('^', 2 * @i - 1);   -- one layer of leaves
    SET @i += 1;
END;

PRINT REPLICATE(' ', @height) + '|||';      -- trunk
PRINT REPLICATE(' ', @height) + '|||';
PRINT '';
PRINT CONCAT('Merry Christmas from SQL Server! ', YEAR(GETDATE()));