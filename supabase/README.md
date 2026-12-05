# DIAN Backend di Supabase (24/7 Cloud AI & Memory)

Dengan setup ini, **Chat AI DIAN**, **AI Usage/Limit**, dan **Personal Memory** tetap berjalan 24/7 di Supabase meskipun PC Windows mati.

## 1. Deploy Database & Edge Function
1. Buat project baru di **https://supabase.com/dashboard**.
2. Login & hubungkan project dari folder root repo:
   ```powershell
   npx supabase login
   npx supabase link --project-ref <PROJECT_REF_ANDA>
   ```
3. Push skema database (`conversations`, `messages`, `memories`, `ai_usage_logs`, `audit_logs` + RLS):
   ```powershell
   npx supabase db push
   ```
   *(Atau jalankan isi `supabase/migrations/202612050001_dian_schema.sql` langsung di **SQL Editor** dashboard Supabase.)*
4. Set Secrets di Supabase:
   ```powershell
   npx supabase secrets set DIAN_API_TOKEN="EndyMahavira24!!@" AI_PROVIDER="gemini" AI_MODEL="gemini-3.5-flash-lite" AI_API_KEY="<GEMINI_API_KEY_ANDA>"
   ```
5. Deploy Edge Function `dian-api`:
   ```powershell
   npx supabase functions deploy dian-api --no-verify-jwt
   ```

## 2. Hubungkan ke Aplikasi Android / Chrome
URL backend Supabase Anda adalah:
`https://<PROJECT_REF_ANDA>.supabase.co/functions/v1/dian-api`

Jalankan / build aplikasi dengan:
```powershell
flutter run -d chrome --dart-define=DIAN_BACKEND_URL=https://<PROJECT_REF_ANDA>.supabase.co/functions/v1/dian-api --dart-define=DIAN_BACKEND_TOKEN=EndyMahavira24!!@
```
