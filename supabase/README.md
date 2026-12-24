# Trainer Match: backend setup (about 15 minutes)

These are the pages at `levicox.com/find-a-trainer/`. They work in **preview mode** until you finish these steps. In preview mode the forms work but nothing is saved, and the dashboards show sample data at `/find-a-trainer/dashboard/?demo=admin`.

## Status
Done 10 Dec 2026: project `trainer-match` (ref `tqivbwyjczzzutcskkzz`) in the Levi Cox Fitness org, schema applied, Site URL and redirect allow-list set, keys in `config.js`. Still to do: the admin grant (step 4).

Sign-in emails come from hello@levicox.com via Resend (connected 10 Dec 2026) with a 6-digit code plus a one-tap link.

## 1. Create the Supabase project
1. Go to supabase.com, open **New project**, name it `levi-cox-fitness`, and pick region **East US**.
2. Open **SQL Editor**, choose **New query**, paste all of `trainer-match-schema.sql`, and click **Run**.

## 2. Turn on email-code sign-in
1. Go to **Authentication → Sign In / Providers → Email** and turn it on. You can leave "Confirm email" on.
2. Go to **Authentication → Email Templates → Magic Link** and replace the body with a template that shows the code:
   ```html
   <h2>Your Levi Cox Fitness code</h2>
   <p>Enter this code to continue:</p>
   <p style="font-size:28px;font-weight:800;letter-spacing:6px">{{ .Token }}</p>
   <p>It expires in 1 hour. If you didn't request it, ignore this email.</p>
   ```
   Make the same change to the **Confirm signup** template.
3. Go to **Authentication → URL Configuration** and set Site URL to `https://levicox.com`.
4. Recommended: under **Authentication → SMTP**, connect a real sender such as Resend (free tier) using a levicox.com address. Supabase's built-in email only sends a few messages an hour.

## 3. Connect the website
In **Project Settings → API**, copy the Project URL and the `anon` public key into `find-a-trainer/assets/config.js`. The anon key is safe to make public because the database rules protect every row.

## 4. Make yourself admin
1. Sign up once through `/find-a-trainer/client/` with your own email. Any answers will do, and you can delete them afterwards.
2. In the SQL Editor, run:
   ```sql
   update public.profiles set role = 'admin' where email = 'levicoxfitness@gmail.com';
   delete from public.clients where id = (select id from public.profiles where email = 'levicoxfitness@gmail.com');
   ```
3. Open `/find-a-trainer/dashboard/`. You'll now see the admin view.

## How a match flows
| Stage | Who acts | What becomes visible |
|---|---|---|
| Client submits | client | Only you see it |
| **Find matches** | you | The 100-point engine ranks approved trainers. The top 5 are saved as suggestions only you can see |
| **Send intro** | you | The trainer sees an anonymous summary: goals, area, schedule overlap, budget, injured body areas |
| Accept | trainer | The client sees the trainer's profile, rates and note |
| Connect | client | Both sides get each other's contact details. The trainer sees health details if the client consented |

Score weights: location 20 · schedule overlap 20 · goals 25 · injury experience 10 · budget 10 · coaching style 10 · special-population fit 5. Hard filters: the trainer is approved and accepting clients, they share at least one session format, the client's gender and language preferences are met, and the trainer hasn't already declined this client. You can change the weights in `score_trainers()`.

## Nice next steps
- **Email alerts:** use Database → Webhooks on `matches` (status changes) and `clients`/`trainers` (inserts) to call a small Edge Function that sends Resend emails, for example "New intro waiting" or "A trainer accepted you".
- **New cities:** add a neighborhood list to `O.neighborhoods` in `assets/match.js`, then set `MARKET` per page. The `market` column already scopes matching.
- **Payments / booking:** link each trainer's Cal.com or Stripe link from their profile once connected.

## New-submission email alerts

New rows in `clients` and `trainers` fire `notify_new_submission()`, which queues a
short summary (contact details and form answers, no health data) in
`private.alert_outbox` and sends it in the background through FormSubmit to
levicoxfitness@gmail.com. The `find-a-trainer-alerts` job runs every 10 minutes and
resends anything not confirmed, up to 5 tries. Sent rows are deleted after 7 days.
Re-submitting a form updates the row and does not alert again. A failed alert can
never block a sign-up. This replaced a Zapier webhook on 24 Dec 2026.

## Sharing a trainer's profile

Admins get a **Share profile** button on each approved trainer (Trainers tab) and a
**Share with {client}** button on each shortlisted match. It calls
`admin_share_trainer()`, which returns a private token stored in `trainer_shares`, and
builds a link to `/find-a-trainer/profile/?s=TOKEN`. That page calls
`get_shared_trainer()` (callable without an account) and shows the trainer's public
profile. Contact details are included only when the "include contact details" box was
ticked for that link. Links expire after 30 days, stop working if the trainer is
paused or rejected, and can be revoked by setting `revoked = true`. Views are counted.
