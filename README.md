BridgeBet.Platform (Supabase)
Files in this folder:
File	What it is
`index.html`	The player website (sports, casino, virtuals, Aviator, jackpot). Works on its own with play credits.
`admin-login.html`	Admin sign-in page (Supabase Auth).
`admin-dashboard.html`	Admin dashboard: overview, payments, bets, matches, players, jackpot, settings, connection check.
`supabase-config.js`	Your Supabase project URL + anon key (paste them in once). Used by both admin pages.
`supabase-schema.sql`	Tables + Row Level Security. Run once in the Supabase SQL Editor.
Set up Supabase
Go to https://supabase.com → New project. Note the region, database password, and project name.
Project Settings → API
Copy Project URL and anon public key into `supabase-config.js`.
Authentication → Providers
Ensure Email is enabled.
SQL Editor → New query
Paste the full contents of `supabase-schema.sql` → Run.
Create your admin login:
Authentication → Users → Add user (email + password).
Copy the user’s UUID.
SQL Editor run:
```sql
     insert into public.admins (user_id, role)
     values ('PASTE-THE-USER-UUID-HERE', 'admin');
     ```
Open `admin-login.html` and sign in with that email/password.
What works today and what does not
The dashboard reads/writes Supabase tables: `users`, `payments`, `withdrawals`, `matches`, `jackpots`, `bets`, `site_config`.
Tables stay empty until the player website (or your Node server) writes real data. `index.html` still keeps play-money accounts in each browser’s localStorage until you connect it to Supabase Auth + tables.
Posting matches, publishing jackpot results, and suspending players work from the dashboard.
Balances, deposits, and withdrawals must be changed only by a Node.js server using the Supabase service_role key (never the anon key in the browser). That matches the RLS policies in `supabase-schema.sql`.
Use the Connection tab after setup to verify this admin can read each table.
Publish on GitHub Pages
Upload every file in this folder to a repository, then Settings → Pages → Deploy from branch `main` / root.
Admin login: `https://<username>.github.io/<repository>/admin-login.html`
To test locally:
```bash
python -m http.server
```
Open http://localhost:8000
M-Pesa (PayHero) + Node.js
Deposits/withdrawals need a small Node server that:
Receives deposit requests from the player site.
Calls PayHero STK Push (`POST https://backend.payhero.co.ke/api/v2/payments`).
Receives the PayHero callback.
Updates `payments` + `users.balance` with the service_role key.
Never allow the browser to update balances directly.
