-- ============================================================
-- Registro — tarifa fija por empleada y servicio
-- ============================================================
-- Algunas colaboradoras no cobran un % sino un importe fijo por servicio
-- (ej. 30 € por cada lifting, cueste 40 € o 45 €). La tarifa se define una
-- vez por (empleada, producto) en /admin/registro/config y se edita solo
-- cuando cambian las condiciones. Si existe, la venta usa ese importe en vez
-- del % de profiles.comision_pct.

-- 1. Tabla de tarifas
create table if not exists registro_tarifas_fijas (
  empleada_id  uuid not null references profiles(id) on delete cascade,
  producto_id  uuid not null references registro_productos(id) on delete cascade,
  importe      numeric(10,2) not null check (importe >= 0),
  updated_at   timestamptz not null default now(),
  primary key (empleada_id, producto_id)
);

alter table registro_tarifas_fijas enable row level security;

-- Lectura: admins todo; cada empleada con acceso al Registro, las suyas
-- (las necesita el formulario de "Registrar servicio" en su portal).
drop policy if exists tarifas_select on registro_tarifas_fijas;
create policy tarifas_select on registro_tarifas_fijas
  for select to authenticated
  using (
    exists (
      select 1 from profiles p
      where p.id = auth.uid()
        and (p.role in ('owner', 'employee')
             or (registro_tarifas_fijas.empleada_id = p.id and p.portal_registro))
    )
  );

-- Escritura: solo admins.
drop policy if exists tarifas_admin_write on registro_tarifas_fijas;
create policy tarifas_admin_write on registro_tarifas_fijas
  for all to authenticated
  using (
    exists (select 1 from profiles where profiles.id = auth.uid() and profiles.role in ('owner', 'employee'))
  )
  with check (
    exists (select 1 from profiles where profiles.id = auth.uid() and profiles.role in ('owner', 'employee'))
  );

-- 2. La venta guarda si se calculó con importe fijo (null = por %).
-- comision_pct se sigue rellenando (derivado: fijo / precio * 100) porque es
-- NOT NULL y lo usan el histórico y las estadísticas.
alter table registro_ventas
  add column if not exists importe_fijo numeric(10,2);

alter table registro_ventas drop constraint if exists registro_ventas_importe_fijo_check;
alter table registro_ventas
  add constraint registro_ventas_importe_fijo_check
  check (importe_fijo is null or (importe_fijo >= 0 and importe_fijo = parte_empleada));

-- 3. Auditoría: registro_ventas_after_edit ahora también anota cambios de
-- parte_empleada (campo 'parte'). Re-aplicar la sección 4 de
-- sql/registro_edit_ventas.sql (CREATE OR REPLACE, idempotente).
