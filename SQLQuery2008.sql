WITH OrderLineMetrics AS (
SELECT
o.orderid AS OrderID,
o.custid AS CustomerID,
c.companyname AS CustomerName,
c.country AS Country,
COALESCE(c.region,'N/A') AS CleanRegion,
o.orderdate AS OrderDate,
cat.categoryname AS CategoryName,
p.productname AS ProductName,
od.qty AS Quantity,
CAST(od.unitprice * od.qty * (1 - od.discount) AS DECIMAL(10,2)) AS NetSales
FROM Sales.Orders o
INNER JOIN Sales.OrderDetails od
ON o.orderid = od.orderid
INNER JOIN Sales.Customers c
ON o.custid = c.custid
INNER JOIN Production.Products p
ON od.productid = p.productid
INNER JOIN Production.Categories cat
ON p.categoryid = cat.categoryid
)
SELECT *
FROM OrderLineMetrics;