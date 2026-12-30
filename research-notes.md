CLAIM: Tailscale is a WireGuard-based peer-to-peer mesh VPN that sees only metadata, not your data.
QUOTE: "Tailscale sees your metadata, not your data. Tailscale does not (and cannot) inspect your traffic... Your data is end-to-end encrypted and transmitted point-to-point. Your devices' private encryption keys never leave their respective nodes, and our coordination server only collects and exchanges public keys."
URL: https://tailscale.com/security

CLAIM: Tailscale is built on top of WireGuard and creates a peer-to-peer mesh network (tailnet).
QUOTE: "Tailscale is built on top of WireGuard. WireGuard is a modern VPN... [Tailscale] creates a peer-to-peer mesh network (known as a tailnet)."
URL: https://tailscale.com/docs/concepts/what-is-tailscale

CLAIM: Tailscale's core client and DERP relay code are open source; the hosted coordination server is proprietary, but Headscale provides an open-source self-hostable coordination server.
QUOTE: "Tailscale's core client code, including the tailscaled daemon and tailscale CLI, is open source, as is the DERP relay server code... Tailscale also works with the independent Headscale project to help maintain compatibility with Tailscale clients. Headscale provides an open-source, self-hostable coordination server for single-tailnet use cases. Tailscale's own hosted coordination server remains proprietary."
URL: https://tailscale.com/opensource

CLAIM: Tailscale receives metadata about which private nodes connect to which, including public IP addresses.
QUOTE: "We do receive metadata about which of your private nodes connect to which other private nodes, including public IP addresses. This is required to provide the service, as the purpose of Tailscale's coordination server is to help your nodes find each other."
URL: https://tailscale.com/security

CLAIM: Tailscale routes traffic peer-to-peer in most cases, not through its servers.
QUOTE: "Is my traffic routed through your servers? No. Tailscale routes traffic over the shortest path possible. In most cases, this is a direct, peer-to-peer connection."
URL: https://tailscale.com/security

CLAIM: Twingate is a connector-based ZTNA product with a Controller, Clients, Connectors and Relays; the Controller is central coordination.
QUOTE: "Twingate relies on four components—the Controller, Clients, Connectors and Relays... The Controller is the central coordination component for Twingate. It's a multi-tenant component that stores configuration changes via the Admin console, registers Connectors, and issues signed authorizations to Clients."
URL: https://www.twingate.com/docs/how-twingate-works

CLAIM: Twingate does not use WireGuard; it uses a certificate-pinned TLS tunnel between Client and Connector.
QUOTE: "Twingate does not use WireGuard" — instead "a certificate-pinned TLS tunnel" between Client and Connector; "Connectors should never be accessible from the public internet... there is no downside to deploying Connectors on multiple private networks."
URL: https://www.twingate.com/docs/understanding-connectors

CLAIM: Twingate is proprietary and not open source; the Controller cannot be self-hosted.
QUOTE: "Twingate is proprietary and is not open source. The company publishes tap-windows6 under GPLv2, not the full platform. The Client, the Connector, and the Controller are not published as source code. You cannot host the Controller."
URL: https://tailscalealternatives.com/

CLAIM: Twingate does not store or inspect the contents of data flowing over the connection, only routes it.
QUOTE: "Twingate does not store or inspect the contents of the data flowing over that connection – Twingate only assists with routing it efficiently across the internet (via use of a Twingate Relay) to its destination."
URL: https://www.twingate.com/docs/twingate-customer-data

CLAIM: Twingate stores services/config data (user details, groups, resources, policies, network logs, tokens) on its US-hosted Controller.
QUOTE: "There are 3 categories of customer data handled by Twingate: Services Data... user details (names and email addresses), user groups, resource definitions, remote network names, security policies, network logs, access tokens... Storage: Services data is stored on Twingate's Controller infrastructure, which is located on servers in the United States."
URL: https://www.twingate.com/docs/twingate-customer-data

CLAIM: Twingate does not store content data; relays store no traffic or network-identifiable information.
QUOTE: "Content Data... Content data is not stored by Twingate. Relays do not store any traffic or network-identifiable information, and we do not have visibility into the unencrypted contents of that data... No data-carrying connections are terminated at a Relay."
URL: https://www.twingate.com/docs/twingate-customer-data

CLAIM: Twingate does not require open inbound ports to operate (per-app access control).
QUOTE: "Twingate offers better security than a traditional VPN because... it does not require any open inbound ports to operate"
URL: https://www.twingate.com/docs/how-encryption-works-in-twingate

CLAIM: Tailscale Personal plan is free forever for individuals, with unlimited devices and up to 6 users.
QUOTE: "$0 Free forever — For individuals who want to securely connect devices, servers, or software. Access nearly all of Tailscale's offerings and products for free, indefinitely."
QUOTE: "Unlimited user devices; Up to 6 users; Up to 3 ACL groups; Up to 50 tagged resources to start; 1,000 mins per month for ephemeral resources; Access nearly all of Tailscale's features; Try SSH and Kubernetes features."
URL: https://tailscale.com/pricing

CLAIM: Tailscale Standard is $8 per user per month; Premium is $18 per user per month.
QUOTE: "Standard — $8 Per user, per month — Everything in Personal, plus: Unlimited users; Deploy users and groups with SCIM; Up to 10 ACL groups; Configure Tailscale with MDM tools; Device posture integrations with MDM, EDR, XDR."
QUOTE: "Premium — $18 Per user, per month — Everything in Standard, plus: Up to 300 ACL groups; 10,000 mins per month for ephemeral resources; Just-in-time access to resources; Advanced Tailscale SSH; Network flow logs; Log streaming; MagicRoute and regional routing."
URL: https://tailscale.com/pricing

CLAIM: Tailscale recently changed its free tier, raising the user limit from 3 to 6, and moved to seat-based pricing.
QUOTE: "As part of our switchover to seat-based pricing, we've made the free tier more generous and added meaningful new features to both the Standard and Premium plans."
QUOTE: "The new Personal plan now allows 6 users, an increase from the former plan's 3 users."
URL: https://tailscale.com/pricing

CLAIM: Twingate free (Home) tier allows up to 5 users and up to 50 resources.
QUOTE: "Free — Home — Remote access essentials for personal projects and small startups — per user / month — Up to 5 users; Up to 50 Resources."
URL: https://twingate.com/pricing

CLAIM: Twingate Personal is $10 per user per month (up to 7 users); Business is $12 per user per month (up to 100 users).
QUOTE: "Personal — $10 per user / month — Up to 7 users; Secure Service Accounts."
QUOTE: "Business — $12 per user / month — Up to 100 users; SSO via Google Workspace."
URL: https://twingate.com/pricing