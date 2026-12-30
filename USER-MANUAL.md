# On-Phone Express Website and Operations System

## What this system is for

The On-Phone Express website helps customers understand courier services, request and track deliveries, and contact dispatch. Its Supabase operations area gives authorised staff one shared place to review bookings, coordinate riders, message customers, manage optional business accounts, and track basic business figures.

The goal is a clearer path from a customer discovering the company to dispatch completing and reviewing a delivery. The public presentation now follows On-Phone Express?s ?Reliable ? Quick ? Timely? identity with warm red, orange, and yellow accents. The website can support that process; it cannot guarantee more bookings or business growth. Reliable quotes, good service, repeat customers, and correct records still depend on the team.

## The delivery flow

```mermaid
flowchart LR
  A[Customer visits website] --> B[Explores services and coverage]
  B --> C[Submits a one-off request or signs in to an approved business account]
  C --> D[Supabase saves request and creates reference]
  D --> E[Dispatch confirms price and availability]
  E --> F[Dispatch assigns a rider]
  F --> G[Customer sees rider and follows status]
  G --> H[Customer, dispatch and rider message on the delivery]
  G --> I[Rider records collection and progress]
  I --> J[Staff marks delivered]
  J --> K[Tracking page shows arrival and browser alert]
  J --> L[Finance records payments and expenses]
  L --> M[Management reviews delivery and repeat-business trends]
```

The delivery conversation connects the customer, dispatch, and assigned rider through the private tracking page. The tracking page checks for updates regularly and can show a browser notification while it is open. Email/SMS alerts are not configured, so a closed tracking page cannot deliver an alert.

## Public website: pages and features

Anyone can browse the public website without signing in.

The desktop header keeps the main destinations visible and groups secondary pages under **More**. On phones, use the bottom **More** menu for Careers, Blog, About, Business portal, Coverage, Updates, the demo, Staff sign-in, and legal pages. The footer also links to all company pages and dispatch contacts.

### Home

The home page introduces On-Phone Express, provides call, WhatsApp, and booking links, and gives visitors a route quote request. A quote request starts a conversation; dispatch must check the route and confirm the price and availability.

The home page also links to **Explore demo mode** and **Take a platform tour**. Service descriptions and business details should be kept accurate by the company.

### Services

Explains bike, direct, van, and scheduled business delivery options, plus request types for parcels, document collection/exchange, food and grocery delivery, medicine delivery, shopping, and office errands. Choose the closest match on the booking form and include the task list, route, timing, and hand-off details. Dispatch checks whether it can handle the request and confirms the scope, price, and timing. For a shopping errand, agree any budget and payment arrangement with dispatch before work starts; never enter payment credentials in the form. Storage, shelf rental, product picking, and distribution are handled as enquiries because inventory and warehouse capacity are not managed by this system.

### Service requests and shop fulfilment

The public booking and approved business order forms accept parcel and document jobs, food/grocery delivery, medicine, shopping, and office errand requests. These are saved in the existing Supabase `deliveries` workflow with a readable service name and the requested details; they appear in the staff Deliveries queue like other requests. These request types use the existing `deliveries.service` and package detail fields; no additional SQL migration is needed for them. Dispatch reviews each request before confirming that it can be handled, agreeing the price and timing, and assigning a rider. The form does not authorize spending or collect money for an errand. Agree budgets and payment arrangements with dispatch first.

Online shops can contact dispatch about storage, shelf rental, product picking, or distribution. Those services are presented as an enquiry only: this version does not maintain stock quantities, warehouse locations, pick lists, or inventory movements. Do not treat a fulfilment enquiry as an accepted storage service.

### Coverage

Describes the Nairobi service area. For a route outside an area shown, contact dispatch to ask whether it can be handled. The page does not automatically validate a route or promise availability.

### Book a delivery

The customer enters sender and recipient/contact details, pickup or task start, drop-off or task location, a service type, timing, item/task type, and instructions. The options include parcels and documents as well as food/groceries, medicine, shopping, and office errands. For an errand, the sender can enter themselves as the contact/recipient and provide a clear list and budget.

The form includes an optional alternate callback number for the rider, in addition to sender and recipient numbers. When the Supabase migration is applied, submitting the form saves a `requested` delivery and displays its reference and private tracking link. The callback number appears in the delivery conversation for the staff and rider. This is a request, not a confirmed booking. Dispatch still needs to review it and confirm the price and availability.

If Supabase is not configured or the save fails, the site does not claim the request was saved. It offers the WhatsApp handoff instead.

### Contact

Shows the dispatch phone, WhatsApp, email, and office details, plus an enquiry form. The enquiry form prepares a WhatsApp message; it does not create a delivery or save an enquiry to the Supabase operations tables.

### Updates

Provides the website's updates and delivery information. It is a public information page, not an operations inbox.

### About

Explains the company's purpose and local delivery approach: dispatch confirms the route and price, coordinates a rider, and uses delivery history to improve service. Keep company details and promises current.

### Careers

Shows active vacancies created by an Owner or Admin. A listing may include role details, a closing date, and a downloadable role document. Applicants contact the company by email; the system does not collect applications or CVs.

### Blog and newsletter

The Blog displays published company stories, service news, and delivery guidance. Visitors can subscribe with their email address. The address is stored in Supabase for management review; this system does not send newsletter campaigns or confirmation/unsubscribe emails. Owners/Admins can export the opted-in list as CSV and remove an address when requested. Connect an email service and establish an unsubscribe process before sending campaigns.

### Privacy and terms

The **Privacy** page explains the contact, booking, tracking, account, and newsletter information used by the system, including how private tracking links and public media files work. The **Terms** page explains that online requests are not accepted until dispatch confirms the price and availability, and summarizes customer responsibilities. Review both pages against the company’s actual retention schedule, provider region, service commitments, and approved business terms before public launch.

The public site footer links to Privacy and Terms and credits **Brian Murithi** and **Digiwebs**. The established dispatch phone and WhatsApp number remain unchanged.

### Business portal

Business accounts are optional. A repeat customer can open **Business portal**, register with a company name, contact phone, work email, and password, and submit an account request. Supabase creates the account as **Pending**. An Owner or Admin must review and approve it before it can create business deliveries. The company agrees rates, credit, and invoicing terms with management outside the portal.

To let a new business user sign in immediately, an Owner must turn off **Confirm email** in Supabase Dashboard, Authentication, Sign In / Providers, Email, and leave **Allow new users to sign up** enabled. Supabase then returns a session at signup and the portal signs the user in directly. These are project-level settings; the website cannot change them. With email confirmation disabled, Supabase does not verify that a registrant owns the email address. A business account request still starts as Pending and requires Owner/Admin approval before the business dashboard can place orders. If the portal reports that no session was created, check the Confirm email setting.

This release provides one owner login per business account. Business staff invitations and per-member access controls are not exposed in the portal yet.

Once approved, the business owner signs in to `/business/`. The portal supports individual scheduled orders, private business delivery history, rider details, tracking links, and delivery conversations. Its recurring route form supports weekly or monthly plans. Supabase Cron creates a delivery request at each due time. Dispatch still confirms jobs without an approved rate and assigns a rider; a schedule does not guarantee same-day capacity.

### Become a member: individual or business

The homepage has a **Become a member** link and a two-choice membership section. Customers can also open `/account/` directly.

- **Individual account:** enter a full name, phone number, email address, and password. Sign in to view deliveries submitted while signed in. The booking form prefills the saved name, phone, and email. Guest booking remains available and does not require an account.
- **Business account:** continue to the Business portal and enter a company name, account contact, business phone, work email, and password. An Owner/Admin must approve the business request before the business workspace can place business orders.

If Supabase email confirmation is on, confirm the signup email and then sign in. If the individual-account migration is not installed yet, the site will show an account setup message; apply `supabase/customer-accounts.sql` as described in `README.md`. Requests submitted while signed in are associated with the individual customer account. Older guest bookings are not automatically attached to a new account.

### Private delivery tracking

After a live booking is saved, the customer can use its private tracking link to see the reference, route, current status, and customer-visible status events. After assignment, the page displays the rider's name, vehicle, and phone call link. The link includes a private token; share it only with people who need to follow that delivery.

The page's conversation lets the customer add instructions, a callback phone number, or a question. Dispatch and the assigned rider can reply from the staff dashboard. Messages refresh automatically every few seconds. Tracking shows staff-entered updates; it does not show a live GPS position. If a status has not changed, message the team or contact dispatch.

When staff mark the delivery **Delivered**, Supabase records an arrival notice. If the tracking page is open, it shows the arrival banner and can display a browser notification if the customer allowed it. This is not an email or SMS notification; those need an email/SMS provider, which is not configured.

## Explore demo mode

Open **Platform** or choose **Explore demo mode** from the home page. The platform page demonstrates these sample workspaces:

- **Customer:** create a sample delivery request.
- **Business:** enter several sample requests or import a sample CSV file.
- **Dispatch:** review a sample request, confirm it, and assign a sample rider.
- **Rider:** advance an assigned sample delivery through collection, transit, and delivery.
- **Track a delivery:** look up a sample reference and view its sample status history.
- **Management:** see sample counts change as the sample deliveries progress.

Demo records are fictional and saved in that browser only. They do not go to Supabase or appear in the staff dashboard. The demo does not contact a customer, collect money, or track a rider's location. **Reset demo data** restores the sample starting records.

Use this mode to understand the proposed workflow or present the idea. Use `/admin/` for real Supabase delivery records.

## Take the platform tour

The tour opens from **Take a platform tour** on the home page or platform page. It gives an eight-step walkthrough from three viewpoints:

- **Owner:** company discovery through About/Careers/Blog, booking quality, quote approval, optional accounts, dispatch, rider communication, arrival alerts, and business measures.
- **Customer:** booking, private tracking, dispatch confirmation, rider assignment, delivery chat, browser arrival alerts, and repeat use.
- **Business:** optional account application, management approval, one-off scheduling, recurring routes, dispatch confirmation, private history, tracking, and delivery chat.

Use **Back** and **Next** to move through the steps, **Skip** to close the tour, or select another viewpoint. The tour is explanatory; it does not create bookings or change staff data. Its final action takes an individual to booking, a business to the optional account portal, or an owner to contact information.

## Staff sign-in

There is one staff dashboard at `/admin/`. The page adapts its available sections to the signed-in staff member's role; staff do not need separate dashboard websites.

Staff sign in with the email and password for their Supabase Auth user. If access is denied, ask an Owner or Admin to confirm that the Auth user has an active row in `public.profiles` with the correct role.

The expanded parcel, document, food/grocery, medicine, shopping, and errand request types use the existing delivery record and do not require a new SQL migration. Before live staff use, apply `supabase/schema.sql` once, then `supabase/upgrade-existing-project.sql` once. The upgrade installs the business portal, customer messaging, content tables, newsletter, and Storage policies. Run the safe-to-repeat `supabase/storage-setup.sql` to create or repair the public media bucket. Run `supabase/setup-verification.sql` to check for missing tables, functions, and the bucket. Do not rerun the schema or upgrade bundle after success. The first Owner must be bootstrapped in Supabase. Demo staff setup is documented in `README.md` and `supabase/demo-staff.sql`. Auth users must exist before that SQL can create their profiles. Never put a Supabase service or secret key into this website.

## Staff roles

| Role | Main responsibilities | Dashboard access |
| --- | --- | --- |
| **Owner** | Oversee deliveries, staff access, rider records, business account approvals, company content, newsletter subscribers, payments, expenses, and business measures. | Deliveries, Rider directory, Finance, Business accounts, Growth & content, Team access |
| **Admin** | Help manage operations, team access, business account approvals, vacancies, articles, and newsletter subscribers. | Deliveries, Rider directory, Finance, Business accounts, Growth & content, Team access |
| **Dispatch** | Review requests, enter quotes, confirm work with the customer, assign riders, and update delivery status. | Deliveries and Rider directory |
| **Rider** | View deliveries assigned to their linked rider profile and report collection or delivery progress. | Assigned Deliveries and Rider directory |
| **Finance** | Record payments that have actually been received and enter operating expenses. | Deliveries and Finance |

Individual customers submit a request without creating an account. Approved business customers have an Auth login and a business-only dashboard; that is separate from staff roles. A rider needs both an active `rider` staff profile and a matching record in the Rider directory linked to the same Auth user UUID.

## Using the staff dashboard

### Deliveries

The default **Deliveries** view contains the shared queue. Search by reference, customer, phone, location, or service. Use the status filter to narrow the queue.

Each row shows the request reference, customer, route, status, assigned rider, quote, and amount recorded as paid.

- **Review a new request:** confirm the route, parcel, contact details, timing, and service with the customer.
- **Quote:** enter the amount dispatch has approved. The system does not calculate a route price.
- **Assign a rider:** select an active rider from the Rider field. Make sure the rider has agreed to take the job.
- **Update status:** choose the current delivery status and press **Save**. Assigning a rider to a confirmed job marks it assigned. Riders report collection and delivery progress from their assigned records.
- **Open Chat:** view and reply to messages sent through the customer's private tracking page. An alternate callback number appears as a call link.
- **Add delivery:** use **New delivery** when staff need to enter a request received by phone or another channel.

Statuses are `requested`, `quoted`, `confirmed`, `assigned`, `collected`, `in transit`, `delivered`, `failed`, and `cancelled`. Only use a status that matches what has happened. A delivery marked delivered is counted in recorded charges if it has a quote.

### Rider directory

Add a rider's name, phone, vehicle, and optional email. For a rider to sign in and see assigned jobs, enter the UUID of that rider's Auth user in **Auth user UUID**. Staff can pause or reactivate a rider. Paused riders are not offered for new assignments.

### Finance

Finance staff and managers can record a payment against a delivery using **Add received payment**. Only record money that has actually reached the business. The system updates the payment status to partial or paid based on the quote amount.

Use the expense form to record an operating cost with its date and category. The dashboard separates delivery charges, payments, outstanding balances, and entered expenses. These figures are not a profit report: costs may be incomplete, and recorded payments are entered by staff rather than verified by a payment provider.

### Team access

Owners and Admins can connect an existing Auth user by entering its UUID, name, phone, and role. They can change a staff role or pause/reactivate access. The panel does not create Auth users, set passwords, or send invitations. Use Supabase **Authentication → Users** for Auth accounts, then use Team access to grant the application role.

Be careful when changing the Owner role. Removing or pausing the only active Owner could leave the business without an account that can manage access.

### Business accounts

Dispatch can review pending business account requests. Owners and Admins can approve, pause, or reactivate the account. Confirm the company's identity, expected delivery volume, service coverage, rate agreement, and any billing terms before approving. Approval unlocks the business portal; it does not set a rate card or grant credit.

### Growth and content

Owners and Admins open **Growth & content** in the staff dashboard.

- **Careers:** enter the role, location, employment type, summary, details, and optional closing date. Optionally upload a PDF or Word role document (10 MB maximum). Publish it to the Careers page, close/reopen it, or remove it.
- **Blog:** enter a title, introduction, and article text; optionally upload a JPG, PNG, or WebP cover image (10 MB maximum). Save a draft or publish immediately. Articles can be unpublished or removed.
- **Newsletter:** review opted-in addresses, export the current subscriber list as CSV, or remove an address.

Career documents and blog images use a public Storage bucket because the public pages display those files. Do not upload confidential information or applicant records. Applicants use the email action on a vacancy; applications and CVs are not collected by the portal. Newsletter signup stores addresses but does not send campaigns; configure a mailing provider and unsubscribe process before sending.

### Business customer portal

After approval, the business signs in at `/business/` and can:

- Submit one-off delivery requests and choose an optional scheduled date and time.
- See a dashboard of its own active and completed deliveries.
- Open each private tracking link to view status, rider contact, arrival notices, and the delivery conversation.
- Create weekly or monthly recurring route plans and choose the first run time. Each generated job goes to dispatch for a quote.
- Pause or resume a saved recurring route.

Supabase Cron creates each recurring delivery request when its next run is due. Dispatch reviews the request, confirms its price and availability, and assigns a rider. A saved plan does not automatically assign a rider or send a customer message.

## What the dashboard numbers mean

- **Open deliveries:** the latest delivery records not marked delivered, failed, or cancelled.
- **Delivered:** delivery records marked delivered.
- **Recorded charges:** quoted charges on delivered jobs.
- **Payments recorded:** staff-entered amounts received across jobs.
- **Outstanding balance:** positive quote amounts less payments recorded.
- **Expenses entered:** expenses staff have entered.
- **Repeat customers:** phone numbers appearing on more than one loaded delivery.

Treat these as operating indicators, not audited accounts or a forecast. Incorrect or missing records produce misleading totals. Revenue is not profit; profit also depends on complete expenses and other accounting entries.

The current dashboard loads the latest 300 delivery records and up to 100 expenses. If the company grows beyond those amounts, older records will not be included in the displayed totals until reporting is expanded.

## What is and is not connected

**Connected after all listed Supabase migrations are applied:** staff authentication, role-aware access, public booking requests, status history, rider assignments, customer/rider/staff delivery chat, arrival notices, browser alerts while the tracking page is open, optional approved business accounts, business delivery history, weekly/monthly recurring delivery generation, public vacancies and blog posts, management publishing controls, career/blog file storage, and newsletter signup/export. Expenses and staff-recorded payments remain available in the staff dashboard.

**Not currently connected:** arrival email/SMS if the tracking page is closed; automatic WhatsApp messages; newsletter campaign delivery or automated unsubscribe emails; job application/CV intake; online payment processing; automatic invoices; live GPS; photo or signature proof-of-delivery uploads; and live business-account CSV imports. Browser alerts work only while the customer has the tracking page open. The CSV import on the platform page is part of the local demo only. Some public marketing copy describes proof-of-delivery as a service concept; the current operations dashboard does not capture photos or signatures.

## Quick start for a typical delivery

1. Customer submits the website form or signs into an approved business account and creates an order.
2. Dispatch opens **Deliveries**, reviews the request, and confirms the price and availability with the customer.
3. Dispatch enters the approved quote, confirms the job, and assigns an available rider.
4. The customer sees the assigned rider and can add hand-off details or another call number in the delivery chat.
5. Rider signs in, opens the assigned job, and records collection and progress.
6. The customer follows status updates on the private tracking page. When staff mark it delivered, the open page displays an arrival alert.
7. Rider or dispatch marks delivery completed or failed. Finance records any received payment and relevant expenses.
8. Management reviews operational totals, repeat account requests, and recurring routes, then corrects missing records before using them to make decisions.
