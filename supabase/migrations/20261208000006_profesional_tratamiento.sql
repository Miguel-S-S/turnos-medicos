-- Tratamiento con que se muestra al profesional ("Dr.", "Dra.", "Lic."). Se edita desde su perfil.
alter table public.profesionales add column tratamiento text not null default 'Dr.';
