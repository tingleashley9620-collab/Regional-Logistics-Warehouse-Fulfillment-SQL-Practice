-- Reset tables so the script can be re-run cleanly
DROP TABLE IF EXISTS shipment_items;
DROP TABLE IF EXISTS shipments;
DROP TABLE IF EXISTS carriers;
DROP TABLE IF EXISTS warehouse;

-- Create Tables
CREATE TABLE warehouse (
   warehouse_id INT PRIMARY KEY,
   city VARCHAR(60),
   state VARCHAR(10),
   daily_capacity_orders INT 
);

CREATE TABLE carriers (
   carrier_id INT PRIMARY KEY, -- Fixed from carriers_id
   carrier_name VARCHAR(60),
   service_tier VARCHAR(30) -- 'Ground', 'Express', 'Freight'
);

CREATE TABLE shipments (
   shipment_id INT PRIMARY KEY,
   warehouse_id INT,
   carrier_id INT,
   order_date DATE,
   promised_delivery_date DATE,
   actual_delivery_date DATE, -- NULL if still in transit
   order_value DECIMAL(10,2),
   shipping_status VARCHAR(25)
);

CREATE TABLE shipment_items (
   item_id INT PRIMARY KEY,
   shipment_id INT,
   sku VARCHAR(30),
   category VARCHAR(40),
   units INT,
   unit_weight_lbs DECIMAL(6,2)
);

-- Insert sample data
INSERT INTO warehouse VALUES
(1, 'Dallas', 'TX', 1200),
(2, 'Houston', 'TX', 1000),
(3, 'Denver', 'CO', 750),
(4, 'Atlanta', 'GA', 950);

INSERT INTO carriers VALUES
(10, 'Lonestar Freight', 'Freight'),
(20, 'SwiftParcel', 'Express'),
(30, 'HarborLine', 'Ground');

INSERT INTO shipments VALUES
(5001, 1, 20, '2026-11-02', '2026-11-05', '2026-11-05', 420.00, 'delivered'),
(5002, 1, 30, '2026-11-03', '2026-11-05', '2026-11-10', 890.00, 'delivered'),
(5003, 2, 10, '2026-11-04', '2026-11-05', '2026-11-09', 3450.00, 'delivered'),
(5004, 2, 20, '2026-11-06', '2026-11-05', NULL, 610.00, 'in_transit'),
(5005, 3, 30, '2026-11-07', '2026-11-05', '2026-11-16', 275.00, 'returned'),
(5006, 3, 20, '2026-11-08', '2026-11-05', '2026-11-11', 530.00, 'delivered'),
(5007, 4, 10, '2026-11-09', '2026-11-05', '2026-11-15', 4120.00, 'delivered'),
(5008, 4, 30, '2026-11-10', '2026-11-05', '2026-11-16', -120.00, 'canceled'),
(5009, 1, 10, '2026-11-11', '2026-11-05', '2026-11-20', 2890.00, 'delivered'),
(5010, 2, 20, '2026-11-12', '2026-11-05', NULL, 740.00, 'in_transit');

INSERT INTO shipment_items VALUES
(1, 5001, 'SKU-EL-10', 'Electronics', 2, 4.5),
(2, 5001, 'SKU-EL-02', 'Accessories', 3, 0.8),
(3, 5002, 'SKU-HM-44', 'Home Goods', 5, 12.0),
(4, 5003, 'SKU-IN-90', 'Industrial', 4, 85.0),
(5, 5004, 'SKU-EL-18', 'Electronics', 1, 6.2),
(6, 5005, 'SKU-AP-12', 'Apparel', 6, 1.4),
(7, 5006, 'SKU-HM-21', 'Home Goods', 2, 18.5),
(8, 5007, 'SKU-IN-95', 'Industrial', 5, 70.0),
(9, 5008, 'SKU-AC-09', 'Accessories', 1, 1.0),
(10, 5009, 'SKU-IN-88', 'Industrial', 3, 92.0),
(11, 2010, 'SKU-EL-22', 'Electronics', 2, 5.0);

-- Query 1: Shipment Data Quality Audit
SELECT
   shipment_id,
   warehouse_id,
   carrier_id,
   order_date,
   promised_delivery_date,
   actual_delivery_date,
   order_value,
   shipping_status,
   CASE
      WHEN order_value <= 0 THEN 'Non-positive order value'
      WHEN actual_delivery_date < order_date THEN 'Delivery before order date'
      WHEN shipping_status = 'delivered' AND actual_delivery_date IS NULL THEN 'Delivered missing date'
      ELSE 'Other anomaly'
   END AS audit_reason
FROM shipments
WHERE order_value <= 0
   OR actual_delivery_date < order_date
   OR (shipping_status = 'delivered' AND actual_delivery_date IS NULL)
ORDER BY shipment_id;

-- Query 2: Carrier On-Time Delivery Performance
WITH delivered_shipments AS (
   SELECT
      carrier_id,
      shipment_id,
      CASE
         WHEN actual_delivery_date <= promised_delivery_date THEN 1
         ELSE 0
      END AS is_on_time
   FROM shipments
   WHERE shipping_status = 'delivered'
     AND actual_delivery_date IS NOT NULL
     AND order_value > 0
)
SELECT
   c.carrier_name,
   c.service_tier,
   COUNT(ds.shipment_id) AS delivered_count,
   SUM(ds.is_on_time) AS on_time_count,
   ROUND(100.0 * SUM(ds.is_on_time) / COUNT(ds.shipment_id), 1) AS on_time_rate_pct
FROM carriers c
JOIN delivered_shipments ds
   ON c.carrier_id = ds.carrier_id
GROUP BY
   c.carrier_id,
   c.carrier_name,
   c.service_tier
ORDER BY on_time_rate_pct DESC;

WITH shipment_weights AS (
   SELECT
      shipment_id,
      SUM(units * unit_weight_lbs) AS total_weight_lbs
   FROM shipment_items
   GROUP BY shipment_id
),
warehouse_metrics AS (
   SELECT
      w.warehouse_id,
      w.city,
      w.state,
      w.daily_capacity_orders,
      COUNT(s.shipment_id) AS shipment_count,
      COALESCE(SUM(CASE WHEN s.order_value > 0 THEN s.order_value ELSE 0 END), 0) AS net_order_value,
      COALESCE(SUM(sw.total_weight_lbs), 0) AS total_weight_lbs
   FROM warehouse w
   LEFT JOIN shipments s 
      ON w.warehouse_id = s.warehouse_id
   LEFT JOIN shipment_weights sw 
      ON s.shipment_id = sw.shipment_id
   GROUP BY 
      w.warehouse_id, 
      w.city, 
      w.state, 
      w.daily_capacity_orders
)
SELECT
   RANK() OVER (ORDER BY total_weight_lbs DESC) AS weight_rank,
   city,
   state,
   daily_capacity_orders,
   shipment_count,
   ROUND(total_weight_lbs, 1) AS total_weight_lbs,
   ROUND(net_order_value, 2) AS net_order_value,
   ROUND(net_order_value / NULLIF(total_weight_lbs, 0), 2) AS revenue_per_lb
FROM warehouse_metrics
ORDER BY weight_rank, city;






