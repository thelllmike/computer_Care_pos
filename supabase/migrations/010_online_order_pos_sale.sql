-- ============================================================
-- Computer Care POS - Supabase Migration
-- 010_online_order_pos_sale.sql
--
-- Fixes: shipped online orders did not appear in the POS sales,
-- stock or reports.
--
--   1. New link_online_order_sale(): the app now records a shipped
--      online order as a normal POS sale on the computer (stock,
--      serials, payment, reports) and pushes it with sync. This
--      function only links that sale to the order and marks it
--      SHIPPED. It never touches stock, so nothing is deducted twice.
--   2. Sales / sale items created on the server (e.g. by the old
--      process_online_order_delivery, still used by computers on an
--      older app version) got updated_at = NULL and were never pulled
--      by the app. A BEFORE INSERT trigger now fills it in, and
--      existing NULLs are backfilled so those sales sync down.
--   3. The online-order functions could be called with only the
--      public anon key. They are now limited to signed-in users.
--
-- Safe to re-run.
-- ============================================================

-- ==================== 1. LINK SALE TO ORDER ====================

CREATE OR REPLACE FUNCTION link_online_order_sale(
  p_online_order_id TEXT,
  p_sale_id         TEXT,
  p_user_id         TEXT
)
RETURNS JSONB AS $$
DECLARE
  v_order   online_orders%ROWTYPE;
  v_invoice TEXT;
BEGIN
  SELECT * INTO v_order FROM online_orders WHERE id = p_online_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Online order "%" not found', p_online_order_id;
  END IF;

  SELECT invoice_number INTO v_invoice FROM sales WHERE id = p_sale_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sale "%" has not been uploaded yet. Sync, then ship again.', p_sale_id;
  END IF;

  -- Idempotent: already linked to this sale
  IF v_order.linked_sale_id = p_sale_id THEN
    RETURN jsonb_build_object(
      'success', true, 'already_processed', true,
      'invoice_number', v_invoice, 'sale_id', p_sale_id);
  END IF;

  IF v_order.linked_sale_id IS NOT NULL OR v_order.sales_created OR v_order.stock_deducted THEN
    RAISE EXCEPTION 'Order % was already shipped with another sale', v_order.order_number;
  END IF;

  IF v_order.delivery_status NOT IN ('PENDING', 'CONFIRMED', 'PACKED') THEN
    RAISE EXCEPTION 'Order % is % and cannot be shipped',
      v_order.order_number, v_order.delivery_status;
  END IF;

  UPDATE online_orders
  SET stock_deducted  = TRUE,
      sales_created   = TRUE,
      linked_sale_id  = p_sale_id,
      delivery_status = 'SHIPPED',
      shipped_at      = COALESCE(shipped_at, NOW()),
      updated_at      = NOW()
  WHERE id = p_online_order_id;

  RETURN jsonb_build_object(
    'success', true, 'already_processed', false,
    'invoice_number', v_invoice, 'sale_id', p_sale_id);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- ==================== 2. updated_at ON INSERT ====================

CREATE OR REPLACE FUNCTION set_updated_at_on_insert()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = COALESCE(NEW.updated_at, NOW());
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_sales_updated_at_insert ON sales;
CREATE TRIGGER trg_sales_updated_at_insert
  BEFORE INSERT ON sales
  FOR EACH ROW EXECUTE FUNCTION set_updated_at_on_insert();

DROP TRIGGER IF EXISTS trg_sale_items_updated_at_insert ON sale_items;
CREATE TRIGGER trg_sale_items_updated_at_insert
  BEFORE INSERT ON sale_items
  FOR EACH ROW EXECUTE FUNCTION set_updated_at_on_insert();

-- Backfill: rows with NULL updated_at were invisible to the app's sync.
-- (The existing BEFORE UPDATE trigger sets updated_at = NOW().)
UPDATE sales      SET updated_at = NOW() WHERE updated_at IS NULL;
UPDATE sale_items SET updated_at = NOW() WHERE updated_at IS NULL;

-- ==================== 3. PERMISSIONS ====================

REVOKE ALL ON FUNCTION link_online_order_sale(TEXT, TEXT, TEXT)       FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION process_online_order_delivery(TEXT, TEXT)      FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION mark_online_order_delivered(TEXT, TEXT)        FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION link_online_order_sale(TEXT, TEXT, TEXT)    TO authenticated;
GRANT EXECUTE ON FUNCTION process_online_order_delivery(TEXT, TEXT)   TO authenticated;
GRANT EXECUTE ON FUNCTION mark_online_order_delivered(TEXT, TEXT)     TO authenticated;

NOTIFY pgrst, 'reload schema';
