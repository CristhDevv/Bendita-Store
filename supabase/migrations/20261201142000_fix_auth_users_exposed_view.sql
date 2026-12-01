-- =============================================================================
-- Migración de Seguridad: fix_auth_users_exposed_view
-- Fecha: 2026-12-01
-- Descripción:
-- 1. Elimina la vista pública public.profiles_with_email que exponía datos
--    de auth.users a través de la API PostgREST (alerta auth_users_exposed).
-- 2. Crea la función RPC segura admin_search_users_with_email(text) con
--    SECURITY DEFINER y validación estricta de rol administrador (is_admin = true)
--    para uso exclusivo del módulo POS (/admin/caja).
-- =============================================================================

-- 1. Crear RPC seguro para búsqueda de clientes desde el POS administrativo
CREATE OR REPLACE FUNCTION public.admin_search_users_with_email(
  p_query text DEFAULT ''
)
RETURNS TABLE (
  id uuid,
  full_name text,
  phone text,
  email text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_caller_id uuid;
  v_is_admin boolean;
  v_term text;
BEGIN
  v_caller_id := auth.uid();

  -- Control de acceso estricto: requiere sesión autenticada y rol de administrador
  IF current_user <> 'service_role' THEN
    IF v_caller_id IS NULL THEN
      RAISE EXCEPTION 'Acceso denegado: llamada no autenticada';
    END IF;

    SELECT p.is_admin INTO v_is_admin
    FROM public.profiles p
    WHERE p.id = v_caller_id;

    IF v_is_admin IS NOT TRUE THEN
      RAISE EXCEPTION 'Acceso denegado: solo administradores pueden consultar usuarios';
    END IF;
  END IF;

  v_term := COALESCE(TRIM(p_query), '');

  RETURN QUERY
  SELECT
    p.id,
    p.full_name,
    p.phone,
    u.email::text
  FROM public.profiles p
  LEFT JOIN auth.users u ON p.id = u.id
  WHERE
    v_term = ''
    OR p.full_name ILIKE '%' || v_term || '%'
    OR p.phone ILIKE '%' || v_term || '%'
    OR u.email ILIKE '%' || v_term || '%'
  ORDER BY p.created_at DESC
  LIMIT 20;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_search_users_with_email(text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.admin_search_users_with_email(text) FROM anon;
REVOKE EXECUTE ON FUNCTION public.create_pos_sale_transaction(jsonb, jsonb) FROM anon;
GRANT EXECUTE ON FUNCTION public.admin_search_users_with_email(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_search_users_with_email(text) TO service_role;

-- 2. Eliminar la vista pública que exponía auth.users
DROP VIEW IF EXISTS public.profiles_with_email;
