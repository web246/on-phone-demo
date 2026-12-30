# Build Prompt: Nation Courier Nakuru Website and Delivery Management System

Act as a senior product designer and full-stack engineer. Build a polished, production-minded courier website and delivery management system for **Nation Courier Nakuru**, serving Nakuru, Kenya. The result should combine a memorable, high-quality 3D public website with genuinely useful customer and staff experiences.

## Start by understanding the project

- Inspect the existing repository, framework, routes, dependencies, and established patterns before changing anything.
- Reuse appropriate existing components and functionality, but rebrand the experience for Nation Courier Nakuru. Do not retain another company's name, logo, copy, colors, contact details, service claims, or identifying assets.
- Keep changes focused, preserve working behavior, and use the project's current stack unless there is a compelling, explained reason to change it.
- If essential business facts or credentials are missing, build the feature with clearly marked configuration placeholders. Do not invent phone numbers, addresses, prices, service areas, opening hours, customer testimonials, or operational promises.
- Deliver working flows, not static mockups. Label sample records and simulated integrations as demos.

## Product goals

1. Help prospective customers understand available courier services and request a delivery easily.
2. Let customers securely view their own delivery history and track deliveries using an appropriate private access method.
3. Give authorized staff the tools to process requests, coordinate riders, update customers, and review operations.
4. Make the brand feel modern, dependable, local to Nakuru, and distinctive through tasteful 3D motion and visual storytelling.
5. Work well on phones, including slower connections and reduced-motion preferences.

## Brand and visual direction

Create a bold, contemporary visual identity for Nation Courier Nakuru. Make thoughtful use of deep navy or charcoal, a confident accent color, warm neutrals, strong typography, generous spacing, and clear contrast. Do not assume official brand colors or an existing logo: create a clean text-based wordmark or a replaceable logo placeholder until approved brand assets are provided.

The public home page should feel like a premium, interactive 3D experience, not a generic courier template:

- Build a striking hero featuring an original 3D-inspired courier, parcel, route, or Nakuru-inspired environment. Use lightweight CSS/SVG/canvas work or an existing project-compatible 3D library only when justified.
- Make motion purposeful: convey a parcel journey, route, or delivery hand-off. Keep navigation, headlines, and calls to action easy to find and use.
- Use restrained scroll interactions, layered depth, lighting, and subtle transitions. Avoid motion that obstructs reading or delays the primary booking action.
- Respect `prefers-reduced-motion`; provide accessible non-animated and non-WebGL fallbacks.
- Optimize 3D assets, loading, and mobile performance. Avoid large assets, excessive particles, autoplay audio, or mandatory 3D rendering.
- Use authentic, licensed assets or original graphics. Never use another courier brand's identity or imply an affiliation.

## Public website

Create a cohesive, responsive public experience with appropriate pages or sections for:

- **Home:** clear value proposition, primary “Book a delivery” action, “Track a parcel” action, service overview, trust-building content, and contact options.
- **Services:** configurable service descriptions, such as parcel and document delivery, same-day or scheduled delivery, business deliveries, and other services only when confirmed by the business.
- **Coverage:** explain Nakuru service coverage and how to ask about other destinations. Do not promise specific routes or delivery times without approved data.
- **Booking:** a simple mobile-friendly delivery request with sender and recipient contacts, pickup and destination, parcel/service details, timing preference, and delivery instructions. Collect only necessary personal information. Clearly state that a request is not confirmed until the company confirms it.
- **Tracking:** enter a tracking reference and securely display only the associated delivery's permitted status and details.
- **About and Contact:** editable company information, verified contact methods, enquiry form, and clear next steps. Keep unknown details as conspicuous placeholders for the owner to supply.
- **Privacy and Terms:** practical starting points for policies that must be reviewed and completed by the business before launch.

Use plain, helpful language and accessible forms with labels, validation, error messages, loading states, and success states. Make call/WhatsApp/email links configurable, and only show them when the business has supplied and verified the corresponding contact details.

## Customer experience

Provide a customer account area with:

- Secure sign-up, sign-in, sign-out, and account recovery, using the existing authentication approach if available.
- A customer dashboard showing that customer's deliveries, current statuses, tracking links, and relevant delivery details.
- A delivery detail/timeline view with clear timestamps and status explanations.
- A new delivery request flow and a way to contact dispatch about an existing request.
- Server-side authorization so customers cannot retrieve another customer's records by changing a URL, reference, or request payload.

If anonymous tracking is supported, use an unguessable private token or an equivalent safe design. A short, sequential, or easily enumerable tracking number must not by itself reveal personal data or sensitive delivery details.

## Staff dashboards and roles

Build a secure staff portal with a consistent layout and role-appropriate navigation. Include the following areas when supported by the project:

- **Owner/Admin:** overview, delivery management, staff and role administration, service and coverage configuration, and operational reports.
- **Dispatch:** incoming requests, review and confirmation, assignment, status oversight, and customer communication.
- **Rider:** mobile-first view of only assigned deliveries, essential pickup/drop-off details, and safe status updates.
- **Finance:** delivery charges and payment records, expense tracking, and summaries with clear distinctions between recorded figures and verified payments.

Implement permission checks on the server/database, not only by hiding interface elements. Follow least privilege. Show useful empty, loading, and error states. Confirm before consequential actions. Keep an audit trail for important status and assignment changes where feasible.

Suggested delivery lifecycle (adapt to existing project conventions): requested → confirmed → assigned → picked up → in transit → delivered, with explicit handling for cancellation, failed delivery, and rescheduling. Keep status history with actor and timestamp. Do not allow arbitrary state changes that break the delivery workflow.

## Data, integrations, and security

- First inspect the existing backend. Reuse it if suitable; otherwise, propose and implement a maintainable backend and database that fit the current stack. Do not expose service-role keys, secrets, or privileged credentials in browser code.
- Create or update schema, migrations, authorization policies, and setup documentation as needed. Ensure public booking and customer tracking do not grant broad database access.
- Validate and authorize all sensitive operations on the server. Protect against insecure direct object references, injection, and accidental exposure of customer contact or address data.
- Store timestamps consistently and display local times in the **Africa/Nairobi** timezone. Use **KES** for currency when showing prices, and only display actual prices when supplied by the business.
- Treat payments as unimplemented unless a real, configured payment provider is integrated and verified. If M-Pesa is requested but credentials or approval are absent, provide a clearly labeled integration boundary or setup instructions—not a fake payment success.
- Treat SMS, email, WhatsApp automation, GPS, proof of delivery, and live tracking as unconfigured until implemented with approved providers and credentials. Do not claim these features work when they do not.
- Minimize personal data, avoid putting private delivery data in public URLs or logs, and document retention and deletion considerations. Provide safe handling for forms and uploaded files if uploads are included.
- Never seed production with realistic-looking fake customer information. Keep demo content visibly fictional and separate from live data.

## Quality requirements

- Responsive, accessible UI: semantic HTML, keyboard support, visible focus, useful form labels, sufficient contrast, and reduced-motion support.
- Consistent design system for typography, spacing, buttons, forms, cards, badges, tables, dialogs, and navigation.
- SEO-ready public pages with accurate metadata and no invented business claims.
- Robust validation and explicit error reporting; no silent failures or success messages when a request was not saved.
- Add focused tests for important behavior, especially authorization, booking validation, delivery status transitions, and private tracking.
- Run the repository's relevant lint, type-check, build, and test commands. Fix issues caused by the implementation and report any checks that cannot run.
- Update the README or setup documentation with environment variables, migrations, local run instructions, test commands, and any remaining owner configuration.

## Acceptance criteria

The work is complete when:

1. The public website clearly identifies Nation Courier Nakuru and has a memorable, performant 3D-inspired visual design with graceful fallbacks.
2. A customer can submit a valid delivery request and receives an accurate result that reflects whether the request was actually saved.
3. Customers can securely access only their own deliveries, and tracking does not expose records to unauthorized users.
4. Staff can perform the delivery actions allowed by their roles, and unauthorized actions are denied by backend enforcement.
5. The mobile rider experience is usable on a phone, and updates create a coherent delivery timeline.
6. Unknown company facts and unconfigured integrations are explicitly marked for owner setup rather than fabricated.
7. Tests and project checks relevant to the changes pass, and setup/documentation explains how to run the system.

At the end, summarize the implemented pages and workflows, key files changed, setup steps, checks run, and any business facts or provider credentials the owner still needs to supply.
