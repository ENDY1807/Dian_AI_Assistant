-- Ensure service_role used by Edge Functions has full access to public tables & sequences.
grant usage on schema public to service_role;
grant all privileges on all tables in schema public to service_role;
grant all privileges on all sequences in schema public to service_role;
