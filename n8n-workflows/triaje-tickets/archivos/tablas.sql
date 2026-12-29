CREATE EXTENSION IF NOT EXISTS vector;
CREATE SCHEMA IF NOT EXISTS soporte;

-- Equipos: la categoría decide a quién se asigna el ticket
CREATE TABLE IF NOT EXISTS soporte.equipos (
  categoria TEXT PRIMARY KEY,
  nombre    TEXT NOT NULL,
  email     TEXT NOT NULL
);

INSERT INTO soporte.equipos (categoria, nombre, email) VALUES
  ('facturacion', 'Finanzas',            'finanzas@ejemplo.com'),
  ('tecnico',     'Soporte Técnico',     'tecnico@ejemplo.com'),
  ('cuenta',      'Accesos y Cuentas',   'cuentas@ejemplo.com'),
  ('ventas',      'Ventas',              'ventas@ejemplo.com'),
  ('otro',        'Atención General',    'atencion@ejemplo.com')
ON CONFLICT (categoria) DO NOTHING;

CREATE TABLE IF NOT EXISTS soporte.tickets (
  id                 BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_externo         TEXT UNIQUE NOT NULL,
  cliente_email      TEXT NOT NULL,
  asunto             TEXT NOT NULL,
  descripcion        TEXT NOT NULL,
  categoria          TEXT REFERENCES soporte.equipos (categoria),
  urgencia           TEXT CHECK (urgencia IN ('baja','media','alta','critica')),
  confianza          NUMERIC(3,2) CHECK (confianza BETWEEN 0 AND 1),
  respuesta_sugerida TEXT,
  duplicado_de       BIGINT REFERENCES soporte.tickets (id),
  similitud          NUMERIC(4,3),
  estado             TEXT NOT NULL DEFAULT 'nuevo'
                     CHECK (estado IN ('nuevo','clasificado','duplicado','en_revision','respondido')),
  embedding          VECTOR(1536),
  creado_en          TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Documentación para las respuestas (formato del nodo PGVector de n8n)
CREATE TABLE IF NOT EXISTS public.documentos_soporte (
  id        UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  text      TEXT,
  metadata  JSONB,
  embedding VECTOR(1536)
);
