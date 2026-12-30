# OnPhone Express Courier

Customer-facing static website for On-Phone Express Courier, built with HTML, CSS and vanilla JavaScript.

## Run locally

```powershell
python -m http.server 4173 --bind 127.0.0.1
```

Open <http://127.0.0.1:4173/>.

## Pages

- `/home/` ? home page
- `/services/` ? service options and quote requests
- `/coverage/` ? Nairobi delivery areas
- `/book/` ? delivery request form
- `/updates/` ? customer updates and delivery tips
- `/contact/` ? dispatch contact details and enquiry form
- `/platform/` ? fictional workflow demo
- `/admin/` ? authenticated Supabase operations dashboard
- `/track/` ? private customer delivery tracking
- `/account/` ? individual customer membership, sign-in and linked delivery history
- `/business/` ? optional business account signup and delivery portal
- `/about/` ? company purpose and delivery approach
- `/careers/` ? public vacancies managed by Owners and Admins
- `/blog/` ? company articles and newsletter signup
- `/privacy/` ? information use, tracking links, storage and contact rights
- `/terms/` ? delivery request, quote, business account and website terms
- `USER-MANUAL.md` ? customer, demo, tour, staff role and operations instructions

Shared rendering and public-page interactions are in `app.js`. The optional fictional walkthrough is in `demo.js`; production operations use `admin.js` and Supabase. The logo and courier photographs are in `assets/`. Clean page URLs use folders with `index.html`; old .html URLs redirect to those routes.

## Supabase setup

1. Create a Supabase project. In `supabase/config.js`, set its Project URL and anon/public key. Never use the service role key in browser code.
2. Run `supabase/schema.sql` once in the Supabase SQL Editor. It creates delivery, status-history, rider, staff and expense tables, row-level security, public booking and private tracking functions. If it has already run successfully, **do not run it again**.
3. For an existing project where `schema.sql` is already applied, run `supabase/upgrade-existing-project.sql` once. It applies the staff security patch, individual and business customer accounts, delivery messaging, Careers/Blog/newsletter tables, and the public Storage bucket with upload policies. The bundle includes `security_patch.sql`, `customer-business-portal.sql`, `content-growth.sql`, and `customer-accounts.sql`; do not rerun it after it succeeds.
   If the older upgrade bundle was already applied before individual accounts were added, run `supabase/customer-accounts.sql` once. For a new project, run `schema.sql` first, then the upgrade bundle once.
   Run `supabase/storage-setup.sql` to create/repair the publication bucket and policies; this file is safe to rerun. Then run the read-only `supabase/setup-verification.sql` and confirm every row says `OK`.
   For immediate signup and login without a confirmation email, go to **Authentication, Sign In / Providers, Email**, turn off **Confirm email**, and leave **Allow new users to sign up** on. Otherwise, customers must confirm their email and then sign in. Business requests remain Pending until an Owner/Admin approves them. With email confirmation off, the project does not verify that signups own their email addresses. This is a project-level setting; the website cannot change it.
4. In Supabase Authentication, create the owner staff account. Copy its user UUID and run this in the SQL Editor, replacing the values:

   ```sql
   insert into public.profiles (id, full_name, role, active)
   values ('AUTH_USER_UUID', 'Owner Name', 'owner', true);
   ```

5. Open `/admin/` and sign in. In **Team access**, create a staff profile for each Auth user by pasting that user's UUID and choosing a role. To make demo staff, create demo Auth users with email addresses you control in Supabase Authentication first; the dashboard never invents passwords or sends invitations. The project currently has one role-aware staff dashboard, not separate dashboard deployments.
6. Add rider records in the Rider directory and set their Auth user UUID in the profile ID field. That link limits their dashboard to assigned deliveries.
7. Serve the folder over HTTP (not `file://`). Public bookings are stored centrally, private tracking links show assigned riders and messages, approved businesses can manage one-off and recurring delivery requests, and Owners/Admins can publish company content.

### Optional demo staff accounts

For a test project, create five users in **Authentication → Users → Add user** with these emails: `demo.owner@example.test`, `demo.admin@example.test`, `demo.dispatch@example.test`, `demo.rider@example.test`, and `demo.finance@example.test`. Set temporary passwords. If **Confirm email** is enabled, confirm these test users in Supabase; if it is disabled, no confirmation step is needed. Then run `supabase/demo-staff.sql` in SQL Editor. It creates or updates the five role profiles, links the demo rider record, and adds three fictional deliveries for the dashboards and tracking page. The SQL deliberately does not insert into Supabase's internal `auth.users` table or store passwords.

The admin dashboard reports completed delivery charges, recorded payments and entered expenses separately. It does not process payments or prove that funds were received. The platform page remains an explicitly fictional browser demo; it is not the live operations system.

Supabase provides authentication, Postgres storage, row-level policies, recurring jobs and browser-visible arrival notices for this build. A customer tracking page must be open for browser alerts; no email/SMS provider, online payments, photo/signature proof, GPS or invoicing integration is configured.

The newsletter form stores opt-in addresses for Owner/Admin review and CSV export. It does not send campaigns; connect an email provider before sending. Careers attachments and blog cover images are public files because they are displayed on public pages. Do not upload private applicant records or sensitive business documents to this bucket.
