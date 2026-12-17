-- ============================================================
-- Computer Care POS - Supabase Migration
-- 011_online_order_source_settlement_returns.sql
--
-- Online orders: where they came from, who pays delivery,
-- getting paid (COD / Daraz payouts) and returns.
--
--   order_source        DIRECT (phone, Facebook, website) or DARAZ
--   platform_order_ref  Daraz order number
--   ship_by_date        Daraz shipping deadline (late = penalty)
--   delivery_paid_by    CUSTOMER (fee added to the bill) or SHOP
--   shop_delivery_cost  What the shop pays the courier (an expense)
--   settlement_status   NONE (paid at the shop / prepaid),
--                       PENDING (courier or Daraz still owes us),
--                       SETTLED (payout received)
--   settled_amount      Money actually received
--   settlement_fees     Expected − received (commission, COD fee…)
--   return_cost         Penalty + return shipping on a returned order
--   penalty_amount      Other penalties on the order (late shipping,
--                       seller cancellation…), each also an expense
--
-- Returning an order is done by the app: it returns the POS sale
-- on the computer (stock and serials back in), records the cost as
-- an expense, then sets these columns. Nothing here touches stock.
--
-- Safe to re-run.
-- ============================================================

ALTER TABLE online_orders
  ADD COLUMN IF NOT EXISTS order_source       TEXT             NOT NULL DEFAULT 'DIRECT',
  ADD COLUMN IF NOT EXISTS platform_order_ref TEXT,
  ADD COLUMN IF NOT EXISTS ship_by_date       TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS delivery_paid_by   TEXT             NOT NULL DEFAULT 'CUSTOMER',
  ADD COLUMN IF NOT EXISTS shop_delivery_cost DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS settlement_status  TEXT             NOT NULL DEFAULT 'NONE',
  ADD COLUMN IF NOT EXISTS settled_amount     DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS settlement_fees    DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS settled_at         TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS return_cost        DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS return_reason      TEXT,
  ADD COLUMN IF NOT EXISTS returned_at        TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS penalty_amount     DOUBLE PRECISION NOT NULL DEFAULT 0.0;

CREATE INDEX IF NOT EXISTS idx_online_orders_customer_phone    ON online_orders(customer_phone);
CREATE INDEX IF NOT EXISTS idx_online_orders_settlement_status ON online_orders(settlement_status);
CREATE INDEX IF NOT EXISTS idx_online_orders_order_source      ON online_orders(order_source);

NOTIFY pgrst, 'reload schema';
