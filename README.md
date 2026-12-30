# aws-foundation

Foundation provides a single resource to manage your entire AWS foundation, from solo developer to enterprise. Start simple and evolve as you grow.

## What Foundation Composes

Foundation is a unified API that composes four specialized XRDs:

| Component | Purpose | Documentation |
|-----------|---------|---------------|
| **[Organization](../aws-organization)** | AWS Organization, OUs, accounts, delegated administrators | Consolidated billing, SCPs, account factory |
| **[Identity Center](../aws-identity-center)** | SSO groups, users, permission sets, account assignments | Single sign-on, time-limited credentials, federation-ready |
| **[IPAM](../aws-ipam)** | IP address pools, automatic allocation | No overlapping CIDRs, dual-stack IPv6, compliance tracking |
| **[Network](../aws-network)** | VPCs, subnets, route tables, NAT gateways | Per-account VPCs with IPAM allocation, consistent layouts |

**Why one resource?**
- Account names are referenced everywhere and automatically resolved to AWS account IDs
- Each account gets a ProviderConfig for cross-account access via `OrganizationAccountAccessRole`
- An account with no `ou` is placed directly under the organization root; it is resolved by name everywhere exactly like an account in an OU
- IPAM pool names are resolved to pool IDs for network CIDR allocation
- Networks automatically target the correct account via their ProviderConfig
- Single source of truth for your entire AWS foundation

## Prerequisites

**Identity Center must be enabled manually** (one-time setup):

1. Go to [IAM Identity Center console](https://console.aws.amazon.com/singlesignon)
2. Click **Enable** and choose **Enable with AWS Organizations**
3. Note the **Instance ARN** and **Identity Store ID** from Settings

These values are required in the `identityCenter` section of your Foundation spec.

## The Journey

### Stage 1: Individual Developer

You have one AWS account. You want SSO access and organized IP allocation for your VPCs.

**What you need:**
- Identity Center for SSO (stop using IAM users)
- IPAM with hierarchical pools (global → regional) for automatic VPC allocation

**Why Identity Center?**
- Federate with Google/Okta/Azure AD later without changing anything
- Time-limited credentials (no long-lived access keys)
- Single place to manage who has access to what

**Why IPAM with hierarchy?**
- Global pools define your address space, regional pools allocate from them
- Request CIDRs from pools instead of manually tracking ranges
- Dual-stack ready (IPv4 + IPv6) for modern workloads
- When you add regions or accounts later, VPCs won't overlap

```yaml
apiVersion: aws.hops.ops.com.ai/v1alpha1
kind: Foundation
metadata:
  name: my-foundation
  namespace: default
spec:
  managementPolicies: ["*"]

  providerConfigRef:
    name: default
    kind: ProviderConfig
  region: us-east-1

  # SSO access - get identityStoreId and instanceArn from AWS SSO console
  identityCenter:
    region: us-east-1
    identityStoreId: d-1234567890
    instanceArn: arn:aws:sso:::instance/ssoins-abcdef

    groups:
      - name: Administrators
        description: Full admin access

    permissionSets:
      - name: AdministratorAccess
        sessionDuration: PT4H  # 4 hour sessions
        managedPolicies:
          - arn:aws:iam::aws:policy/AdministratorAccess

  # IP address management - hierarchical pools for dual-stack networking
  ipam:
    region: us-east-1
    operatingRegions: [us-east-1]

    pools:
      # ═══════════════════════════════════════════════════════════
      # IPv4 Hierarchy: Global → Regional
      # ═══════════════════════════════════════════════════════════
      ipv4:
        # Global pool - top of hierarchy
        - name: ipv4-global
          cidr: 10.0.0.0/8  # 16 million addresses
          allocations:
            netmaskLength:
              default: 12  # Carve /12 per region

        # Regional pool - allocates from global
        - name: ipv4-us-east-1
          sourcePoolRef: ipv4-global
          locale: us-east-1
          cidr: 10.0.0.0/12  # 10.0.0.0 - 10.15.255.255
          allocations:
            netmaskLength:
              default: 16  # /16 per VPC
              min: 16
              max: 24

      # ═══════════════════════════════════════════════════════════
      # IPv6 Pools
      # ═══════════════════════════════════════════════════════════
      ipv6:
        # ULA (private) pools - fd00::/8, not internet-routable
        ula:
          # Global ULA pool
          - name: ipv6-ula-global
            netmaskLength: 40  # AWS assigns from fd00::/8
            allocations:
              netmaskLength:
                default: 44  # Carve /44 per region

          # Regional ULA pool
          - name: ipv6-ula-us-east-1
            sourcePoolRef: ipv6-ula-global
            locale: us-east-1
            netmaskLength: 44
            allocations:
              netmaskLength:
                default: 48  # /48 per VPC
                min: 48
                max: 56

        # GUA (public) pools - Amazon-provided, internet-routable
        gua:
          - name: ipv6-gua-us-east-1
            locale: us-east-1
            netmaskLength: 52
            publicIpSource: amazon
            awsService: ec2
            allocations:
              netmaskLength:
                default: 56  # /56 per VPC
                min: 52
                max: 60

  # ═══════════════════════════════════════════════════════════════════
  # Network - dual-stack VPC with IPAM allocation
  # ═══════════════════════════════════════════════════════════════════
  networks:
    - name: main
      region: us-east-1
      ipam:
        ipv4:
          poolRef: ipv4-us-east-1      # Reference pool by name
          netmaskLength: 16            # /16 = 65k IPs, room to grow
        ipv6Ula:
          poolRef: ipv6-ula-us-east-1  # Private IPv6
          netmaskLength: 56
      subnetLayout:
        availabilityZones: [a]         # Single AZ keeps it simple and cheap
        public:
          enabled: true
          netmaskLength: 24
        private:
          enabled: true
          netmaskLength: 20
      nat:
        enabled: false                 # No NAT - use IPv6 or bastion for egress
```

**Why this network config?**
- **Dual-stack** - IPv4 for compatibility, IPv6 for the future
- **Single AZ** - Simple and cheap; add AZs when you need HA
- **No NAT** - NAT gateways cost ~$32/month; use IPv6 egress or a bastion instead
- **poolRef** - Reference pools by name; Foundation resolves to pool IDs automatically

### Stage 2: Small Team

You're hiring. You need different access levels and maybe a separate dev environment.

**What changes:**
- Add groups for different roles (Developers, ReadOnly)
- Add more permission sets with appropriate policies
- Upgrade network to 3 AZs for high availability and HA stateful workloads (PostgreSQL, etc.)
- Consider adding a second AWS account for dev/staging

```yaml
# Add to identityCenter section:
groups:
  - name: Administrators
    description: Full admin access
  - name: Developers
    description: Can deploy and debug, no IAM changes
  - name: ReadOnly
    description: View resources only

permissionSets:
  - name: AdministratorAccess
    sessionDuration: PT4H
    managedPolicies:
      - arn:aws:iam::aws:policy/AdministratorAccess

  - name: PowerUserAccess
    sessionDuration: PT8H  # Longer sessions for developers
    managedPolicies:
      - arn:aws:iam::aws:policy/PowerUserAccess

  - name: ViewOnlyAccess
    sessionDuration: PT1H
    managedPolicies:
      - arn:aws:iam::aws:policy/ViewOnlyAccess
```

```yaml
# Upgrade network to 3 AZs for stateful workloads:
networks:
  - name: main
    region: us-east-1
    ipam:
      ipv4:
        poolRef: ipv4-us-east-1
        netmaskLength: 16            # /16 = 65k IPs, room to grow
      ipv6Ula:
        poolRef: ipv6-ula-us-east-1
        netmaskLength: 56
    subnetLayout:
      availabilityZones: [a, b, c]   # 3 AZs for stateful apps (PostgreSQL, etc.)
      public:
        enabled: true
        netmaskLength: 24
      private:
        enabled: true
        netmaskLength: 20
    nat:
      enabled: true
      strategy: SingleAz             # NAT in one AZ, saves $64/month vs HA
```

### Stage 3: Multiple Teams

You're growing. A second team needs their own account and VPC.

**What you need:**
- AWS Organization to create and manage accounts
- Organizational Units (OUs) for grouping team accounts
- Permission sets assigned per team
- IPAM pools for automatic IP allocation

**Why Organizations?**
- Consolidated billing
- Service Control Policies (SCPs) for guardrails
- Centralized Identity Center management
- Account factory - spin up new team accounts in minutes

**Why account-per-team?**
- Blast radius isolation between teams
- Clear cost attribution
- Teams own their infrastructure

```yaml
apiVersion: aws.hops.ops.com.ai/v1alpha1
kind: Foundation
metadata:
  name: acme
  namespace: default
spec:
  managementPolicies: ["*"]

  providerConfigRef:
    name: management-account
    kind: ProviderConfig
  region: us-east-1

  tags:
    organization: acme

  # Enable AWS Organizations
  organization:
    awsServiceAccessPrincipals:
      - iam.amazonaws.com
      - sso.amazonaws.com
      - account.amazonaws.com

  # Create OU hierarchy
  organizationalUnits:
    - path: Teams
    - path: Teams/Alpha
    - path: Teams/Beta

  # Team accounts
  accounts:
    - name: acme-alpha
      email: aws-alpha@acme.example.com
      ou: Teams/Alpha

    - name: acme-beta
      email: aws-beta@acme.example.com
      ou: Teams/Beta

  identityCenter:
    region: us-east-1
    identityStoreId: d-1234567890
    instanceArn: arn:aws:sso:::instance/ssoins-abcdef

    groups:
      - name: Administrators
      - name: TeamAlpha
      - name: TeamBeta

    permissionSets:
      - name: AdministratorAccess
        managedPolicies:
          - arn:aws:iam::aws:policy/AdministratorAccess
        assignToGroups: [Administrators]
        assignToAccounts: [acme-alpha, acme-beta]

      # Each team gets access to their account only
      - name: TeamAccess
        sessionDuration: PT8H
        managedPolicies:
          - arn:aws:iam::aws:policy/PowerUserAccess
        assignToGroups: [TeamAlpha]
        assignToAccounts: [acme-alpha]

      - name: TeamAccess
        sessionDuration: PT8H
        managedPolicies:
          - arn:aws:iam::aws:policy/PowerUserAccess
        assignToGroups: [TeamBeta]
        assignToAccounts: [acme-beta]

  ipam:
    region: us-east-1
    operatingRegions: [us-east-1]

    pools:
      ipv4:
        - name: ipv4-global
          cidr: 10.0.0.0/8
          allocations:
            netmaskLength:
              default: 12

        # Regional pool for teams
        - name: ipv4-us-east-1
          sourcePoolRef: ipv4-global
          locale: us-east-1
          cidr: 10.0.0.0/12
          allocations:
            netmaskLength:
              default: 16

      ipv6:
        ula:
          - name: ipv6-ula-global
            netmaskLength: 40
            allocations:
              netmaskLength:
                default: 44

          - name: ipv6-ula-us-east-1
            sourcePoolRef: ipv6-ula-global
            locale: us-east-1
            netmaskLength: 44
            allocations:
              netmaskLength:
                default: 56

        gua:
          - name: ipv6-gua-us-east-1
            locale: us-east-1
            netmaskLength: 52
            publicIpSource: amazon
            awsService: ec2
            allocations:
              netmaskLength:
                default: 56

  # ═══════════════════════════════════════════════════════════════════
  # Networks - each team gets their own VPC
  # ═══════════════════════════════════════════════════════════════════
  networks:
    # Team Alpha VPC
    - name: alpha
      account: acme-alpha
      region: us-east-1
      ipam:
        ipv4:
          poolRef: ipv4-us-east-1
          netmaskLength: 16
        ipv6Ula:
          poolRef: ipv6-ula-us-east-1
          netmaskLength: 56
      subnetLayout:
        availabilityZones: [a, b, c]
        public:
          enabled: true
          netmaskLength: 24
        private:
          enabled: true
          netmaskLength: 20
      nat:
        enabled: true
        strategy: SingleAz

    # Team Beta VPC
    - name: beta
      account: acme-beta
      region: us-east-1
      ipam:
        ipv4:
          poolRef: ipv4-us-east-1
          netmaskLength: 16
        ipv6Ula:
          poolRef: ipv6-ula-us-east-1
          netmaskLength: 56
      subnetLayout:
        availabilityZones: [a, b, c]
        public:
          enabled: true
          netmaskLength: 24
        private:
          enabled: true
          netmaskLength: 20
      nat:
        enabled: true
        strategy: SingleAz
```

### Stage 4: Enterprise

You have multiple product teams, compliance requirements, and need centralized services.

**What changes:**
- Account-per-team model with dedicated VPCs
- Dedicated accounts for security tooling, shared services, logging
- Delegated administration (Identity Center and IPAM managed from platform, not management account)
- Separate IPAM pools per team
- Team-specific permission sets

**Why account-per-team?**
- Blast radius isolation - one team's misconfiguration doesn't affect others
- Clear cost attribution per team
- Teams own their infrastructure, platform provides guardrails
- Easier compliance and audit boundaries

**Why delegate administration?**
- Management account should only manage Organizations
- Reduces blast radius if credentials are compromised
- Teams can self-service within their delegated scope

```yaml
apiVersion: aws.hops.ops.com.ai/v1alpha1
kind: Foundation
metadata:
  name: acme
  namespace: default
spec:
  managementPolicies: ["*"]

  providerConfigRef:
    name: management-account
    kind: ProviderConfig
  region: us-east-1

  tags:
    organization: acme

  organization:
    awsServiceAccessPrincipals:
      - iam.amazonaws.com
      - sso.amazonaws.com
      - account.amazonaws.com
      - ipam.amazonaws.com

  organizationalUnits:
    - path: Security
    - path: Platform
    - path: Teams
    - path: Teams/Alpha
    - path: Teams/Beta
    - path: Teams/Data

  accounts:
    # Security account - GuardDuty, Security Hub, CloudTrail
    - name: acme-security
      email: aws-security@acme.example.com
      ou: Security

    # Platform - Identity Center admin, IPAM admin, CI/CD, shared tooling
    - name: acme-platform
      email: aws-platform@acme.example.com
      ou: Platform

    # Team accounts - each team owns their account
    - name: acme-alpha
      email: aws-alpha@acme.example.com
      ou: Teams/Alpha

    - name: acme-beta
      email: aws-beta@acme.example.com
      ou: Teams/Beta

    - name: acme-data
      email: aws-data@acme.example.com
      ou: Teams/Data

  # Delegate Identity Center and IPAM to platform
  delegatedAdministrators:
    - servicePrincipal: sso.amazonaws.com
      account: acme-platform
    - servicePrincipal: ipam.amazonaws.com
      account: acme-platform

  identityCenter:
    region: us-east-1
    identityStoreId: d-1234567890
    instanceArn: arn:aws:sso:::instance/ssoins-abcdef

    groups:
      - name: PlatformAdmins
        description: Full access to all accounts
      - name: SecurityTeam
        description: Security tooling access
      - name: TeamAlpha
        description: Alpha team members
      - name: TeamBeta
        description: Beta team members
      - name: DataEngineers
        description: Data team members

    permissionSets:
      - name: AdministratorAccess
        managedPolicies:
          - arn:aws:iam::aws:policy/AdministratorAccess
        assignToGroups: [PlatformAdmins]
        assignToAccounts: [acme-platform, acme-security, acme-alpha, acme-beta, acme-data]

      - name: SecurityAudit
        managedPolicies:
          - arn:aws:iam::aws:policy/SecurityAudit
        assignToGroups: [SecurityTeam]
        assignToAccounts: [acme-security, acme-alpha, acme-beta, acme-data]

      # Team-specific access - each team only gets access to their account
      - name: TeamAccess
        sessionDuration: PT8H
        managedPolicies:
          - arn:aws:iam::aws:policy/PowerUserAccess
        assignToGroups: [TeamAlpha]
        assignToAccounts: [acme-alpha]

      - name: TeamAccess
        sessionDuration: PT8H
        managedPolicies:
          - arn:aws:iam::aws:policy/PowerUserAccess
        assignToGroups: [TeamBeta]
        assignToAccounts: [acme-beta]

      - name: DataAccess
        sessionDuration: PT8H
        managedPolicies:
          - arn:aws:iam::aws:policy/PowerUserAccess
        assignToGroups: [DataEngineers]
        assignToAccounts: [acme-data]

  ipam:
    # Created with spec.providerConfigRef (the management account). To host the
    # IPAM in the delegated administrator account instead, point it at that
    # account's ProviderConfig:
    #   providerConfigRef:
    #     name: acme-platform
    region: us-east-1
    operatingRegions: [us-east-1]

    pools:
      # ═══════════════════════════════════════════════════════════
      # IPv4 Hierarchy: Global → Regional
      # ═══════════════════════════════════════════════════════════
      ipv4:
        # Global pool - top of hierarchy
        - name: ipv4-global
          cidr: 10.0.0.0/8
          allocations:
            netmaskLength:
              default: 12  # Carve /12 per region

        # Regional pool for teams
        - name: ipv4-us-east-1
          sourcePoolRef: ipv4-global
          locale: us-east-1
          cidr: 10.0.0.0/12
          allocations:
            netmaskLength:
              default: 16

        # Platform pool
        - name: ipv4-us-east-1-platform
          sourcePoolRef: ipv4-global
          locale: us-east-1
          cidr: 10.16.0.0/16
          allocations:
            netmaskLength:
              default: 20

      # ═══════════════════════════════════════════════════════════
      # IPv6 Pools - ULA and GUA
      # ═══════════════════════════════════════════════════════════
      ipv6:
        ula:
          - name: ipv6-ula-global
            netmaskLength: 40
            allocations:
              netmaskLength:
                default: 44

          - name: ipv6-ula-us-east-1
            sourcePoolRef: ipv6-ula-global
            locale: us-east-1
            netmaskLength: 44
            allocations:
              netmaskLength:
                default: 56

        gua:
          - name: ipv6-gua-us-east-1
            locale: us-east-1
            netmaskLength: 52
            publicIpSource: amazon
            awsService: ec2
            allocations:
              netmaskLength:
                default: 56

  # ═══════════════════════════════════════════════════════════════════
  # Network Defaults - consistent subnet layouts
  # ═══════════════════════════════════════════════════════════════════
  networkDefaults:
    subnetLayout:
      availabilityZones: [a, b, c]
      public:
        enabled: true
        netmaskLength: 24
      private:
        enabled: true
        netmaskLength: 20
    nat:
      enabled: true
      strategy: SingleAz

  # ═══════════════════════════════════════════════════════════════════
  # Networks - each team gets their own VPC
  # ═══════════════════════════════════════════════════════════════════
  networks:
    # Team Alpha VPC
    - name: alpha
      account: acme-alpha
      region: us-east-1
      ipam:
        ipv4:
          poolRef: ipv4-us-east-1
          netmaskLength: 16
        ipv6Ula:
          poolRef: ipv6-ula-us-east-1
          netmaskLength: 56

    # Team Beta VPC
    - name: beta
      account: acme-beta
      region: us-east-1
      ipam:
        ipv4:
          poolRef: ipv4-us-east-1
          netmaskLength: 16
        ipv6Ula:
          poolRef: ipv6-ula-us-east-1
          netmaskLength: 56

    # Data team VPC
    - name: data
      account: acme-data
      region: us-east-1
      ipam:
        ipv4:
          poolRef: ipv4-us-east-1
          netmaskLength: 16
        ipv6Ula:
          poolRef: ipv6-ula-us-east-1
          netmaskLength: 56

    # Platform VPC - shared tooling, CI/CD
    - name: platform
      account: acme-platform
      region: us-east-1
      ipam:
        ipv4:
          poolRef: ipv4-us-east-1-platform
          netmaskLength: 16
        ipv6Ula:
          poolRef: ipv6-ula-us-east-1
          netmaskLength: 56
```

**Network status:**
```yaml
status:
  networks:
    - name: alpha
      account: acme-alpha
      region: us-east-1
      ready: true
      vpcId: vpc-abc123
      cidr:
        ipv4: "10.0.0.0/16"
```

### Stage 5: Import Existing Resources

Already have an AWS Organization, Identity Center, IPAM, RAM shares, or VPCs? A Foundation can adopt them as they are. `hops scan` reads an AWS organization and writes this Foundation for you; [`examples/foundations/scan-import.yaml`](examples/foundations/scan-import.yaml) shows the shape it writes.

**How importing works**
- `externalName` is the ID (or ARN) of the resource that already exists. It is adopted, not created.
- `managementPolicies` say what Crossplane may do. `["Observe"]` reads AWS and changes nothing. `["Create", "Observe", "Update", "LateInitialize"]` manages a resource but never deletes it. Set it for the whole Foundation, or on one organization, OU, account, group, permission set, pool, share, or network.
- `forProvider` carries a value exactly as it is in AWS (a name, a description, the whole tag set) in place of what the packages would write, so taking over management later changes nothing.
- The Foundation still creates a ProviderConfig per account. They live in the control plane, not in AWS, in `memberAccountsProviderConfigs.namespace` (default `default`): use the Foundation's namespace, so that an IPAM, RAM share, or network that names an account finds it. Each assumes `OrganizationAccountAccessRole` in its account unless `roleName` says otherwise (below).

```yaml
apiVersion: aws.hops.ops.com.ai/v1alpha1
kind: Foundation
metadata:
  name: acme
  namespace: default
spec:
  managementPolicies: ["Observe"]  # Read everything, change nothing

  providerConfigRef:
    name: management-account
    kind: ProviderConfig
  region: us-east-1

  # aws organizations describe-organization
  organization:
    externalName: o-abc123xyz
    featureSet: ALL
    enabledPolicyTypes:          # Exactly these. [] means none
      - SERVICE_CONTROL_POLICY

  # OU paths hold letters, digits, and hyphens only
  organizationalUnits:
    - path: Workloads
      externalName: ou-abc1-workloads
      forProvider:
        tags: {}                 # Exactly the tags it has: none
    - path: Workloads/Prod-EU
      externalName: ou-abc1-prodeu
      forProvider:
        name: Prod EU            # The OU's name in AWS, when it is not the path segment
        tags: {}

  accounts:
    - name: acme-prod            # A key: a Kubernetes name
      email: aws-prod@acme.example.com
      ou: Workloads/Prod-EU      # Must be a path in organizationalUnits
      externalName: "222222222222"
      forProvider:
        name: Acme Prod          # The account's name in AWS
        tags:                    # Exactly the tags it has
          Environment: prod
    # No ou: the account sits directly under the organization root
    - name: acme-legacy
      email: aws-legacy@acme.example.com
      externalName: "333333333333"
      forProvider:
        name: Legacy Billing (2019)
        tags: {}

  delegatedAdministrators:
    - servicePrincipal: ipam.amazonaws.com
      account: acme-prod         # An account of this Foundation, by name
    - servicePrincipal: guardduty.amazonaws.com
      accountId: "555555555555"  # Any other account, by ID

  # Customer policies and what each is attached to (not p-FullAWSAccess)
  policies:
    - name: deny-leave           # A key
      externalName: p-abcd1234
      type: SERVICE_CONTROL_POLICY
      content: '{"Version":"2012-10-17","Statement":[{"Effect":"Deny","Action":"organizations:LeaveOrganization","Resource":"*"}]}'
      forProvider:
        name: Deny leaving       # The policy's name in AWS
        description: ""
        tags: {}
      attachments:
        root: true
        organizationalUnits: [Workloads/Prod-EU]
        accounts: [acme-legacy]
        targetIds: ["555555555555"]  # A root, OU, or account not in this spec

  # Groups, users, and permission sets are passed to IdentityCenter as given
  identityCenter:
    identityStoreId: d-1234567890
    instanceArn: arn:aws:sso:::instance/ssoins-abcdef
    groups:
      - name: Administrators
        externalName: d1fb9590-0091-7072-55a4-dd0778f5d5cb
    permissionSets:
      - name: AdministratorAccess
        # Format: PERMISSION_SET_ARN,INSTANCE_ARN
        externalName: arn:aws:sso:::permissionSet/ssoins-abcdef/ps-12345,arn:aws:sso:::instance/ssoins-abcdef
        description: ""          # It has none in AWS
        managedPolicies:
          - arn:aws:iam::aws:policy/AdministratorAccess
        forProvider:
          tags:                  # Exactly the tags it has
            CostCenter: "1234"
        # One entry per assignment. accountId is an account name or an account ID
        assignments:
          - accountId: acme-legacy
            principal: {type: GROUP, name: Administrators}
          - accountId: acme-prod
            principal: {type: GROUP, id: 44b8f4e8-20a1-7095-6b7c-8d9e0f1a2b3c}  # A group not in this spec

  ipam:
    externalName: ipam-0123456789abcdef0
    # The account that hosts the IPAM. Omit for the management account
    providerConfigRef:
      name: acme-prod
    operatingRegions: [us-east-1]
    # Custom scopes only: the two default scopes need no entry
    scopes:
      - name: lab
        externalName: ipam-scope-0123456789abcdef0
    pools:
      ipv4:
        - name: ipv4
          cidr: 10.0.0.0/8
          externalName: ipam-pool-0123456789abcdef0
          cidrExternalName: 10.0.0.0/8_ipam-pool-0123456789abcdef0  # Format: cidr_pool-id
        - name: lab
          scopeRef: lab          # A pool in the custom scope
          cidr: 10.0.0.0/16
          externalName: ipam-pool-0fedcba9876543210
          cidrExternalName: 10.0.0.0/16_ipam-pool-0fedcba9876543210

  # aws ram get-resource-shares --resource-owner SELF
  ramShares:
    - name: ipam-pools
      externalName: arn:aws:ram:us-east-1:222222222222:resource-share/7ab73972-b505-7e2a-911a-1b0e6a4c5d3f
      shareName: "Network: shared IPAM pools"  # The share's name in AWS
      providerConfigRef:
        name: acme-prod          # The account that owns the share
      forProvider:
        tags:
          Owner: network-team
      # Associations need no external name: list what the share already has
      resources:
        - name: ipv4
          ipamPoolRef: ipv4
      principals:
        - name: legacy
          type: account
          accountRef: acme-legacy
        - name: cert-issuer
          type: iamRole          # or iamUser
          arn: arn:aws:iam::333333333333:role/cert-issuer
        - name: pca-connector-ad
          type: service
          id: pca-connector-ad.amazonaws.com
```

**The organization as it is.** Without `forProvider`, an account is named after its `name` and OUs and accounts get the default tags (`hops.ops.com.ai/managed`, `hops.ops.com.ai/foundation`, ...), which an organization that Hops did not create does not have. `forProvider.name` states the real name, and `forProvider.tags` the exact tag set (`{}` for none), of an OU or an account. `organization.featureSet` and `organization.enabledPolicyTypes` state the organization's own settings: when `enabledPolicyTypes` is absent the Organization enables its four default types, and an empty list means none.

**Pools and shares as they are.** Pools go to the IPAM as given, so what it has for importing them works here too: `additionalCidrs` for a pool with several CIDRs, and `provisionCidr: false` for a top-level public IPv6 pool that has none. The principals of a share are accounts (`accountRef` or `id`), OUs (`ouRef` or `arn`), the organization, IAM roles and users (`arn`) and services (`id`, the service principal). A share is created only once every principal and resource in it resolves, so one without its value holds the share back.

**Accounts directly under the organization root.** An existing account that was never moved into an OU is declared in `accounts` without an `ou`. It gets a ProviderConfig and is resolved by name like any other account: as an assignment target, a RAM share principal, or a network's `account`. The ProviderConfig assumes `OrganizationAccountAccessRole`: an account that joined the organization by invitation only has that role if you created it. An account whose `ou` is not a path in `organizationalUnits` is left out of the Organization.

**An organization that holds only its management account** has no OUs or member accounts to list: `organization.externalName` alone renders the Organization, so it is adopted too. Mind `managementPolicies`: without `["Observe"]`, the Organization manages the organization it adopts, like one with OUs does.

**Policies.** Each entry of `policies` is an organization policy (a service control policy, or another type) with its document in `content`, and `attachments` lists the root, the OUs (by path), the accounts (by name), and any other target (by ID) it is attached to. The provider compares `content` with AWS by meaning, not by text. An attachment is rendered once the policy's ID and the target's ID are known: at once when both are stated as `externalName`, after creation otherwise. Leave out AWS-managed policies such as `p-FullAWSAccess`.

**The role a member-account ProviderConfig assumes** is `OrganizationAccountAccessRole` unless `memberAccountsProviderConfigs.roleName` names another for all accounts, or `accounts[].roleName` for one. The ProviderConfig cannot narrow the role's permissions (the provider's `assumeRoleChain` takes no session policy): for a read-only session, name a role that is read-only.

**The credentials a member-account ProviderConfig starts from** are `{source: PodIdentity}`, which only works on EKS. On any other control plane, state them in `memberAccountsProviderConfigs.credentials`: it is the ProviderConfig's `spec.credentials`, passed through (for example `source: Secret` with a `secretRef`). The ProviderConfig objects keep their own `memberAccountsProviderConfigs.managementPolicies` (default `["*"]`) in an Observe-only Foundation: they are written into the control plane, not into AWS.

**An IPAM without pools** is only rendered with `ipam.enabled: true`.

**VPCs.** A network imports its VPC, subnets, route tables, and gateways by `externalName`: see [`examples/foundations/import-existing.yaml`](examples/foundations/import-existing.yaml), which also shows keeping an imported resource under management without ever deleting it. Every block of a network entry is passed to the Network as given, including `subnets` (a VPC whose subnets the layout cannot describe), `ipam.ipv6Gua` and `ipam.resourcePlanning`, and each block's `forProvider`; only `ipam.ipv4` and `ipam.ipv6Ula` are written in the Foundation's own shape (`poolRef` or `poolId`).

**A VPC of any shape fits in `networks`**, so it needs no Network file of its own. [`examples/foundations/import-network-shapes.yaml`](examples/foundations/import-network-shapes.yaml) uses all of these in one network:

```yaml
spec:
  networks:
    - name: shared
      region: us-east-2
      vpc:
        cidr: 10.60.0.0/16               # With listed subnets, state the range itself
        externalName: vpc-0123456789abcdef0
        secondaryCidrs:                  # IPv4 ranges next to cidr
          - name: pods
            cidr: 100.64.0.0/16
            externalName: vpc-cidr-assoc-0123456789abcdef0
      subnets:
        - name: shared-app-a
          externalName: subnet-0222222222222222a
          cidr: 10.60.16.0/20
          availabilityZone: a
          routeTable: app                # Key of the table it uses, here `private-app`
      routeTables:
        additionalKeys: [private-spare]  # Tables no subnet uses
        externalNames:
          private-app: rtb-0bbbbbbbbbbbbbbb1
          private-spare: rtb-0eeeeeeeeeeeeeee4
        associationExternalNames:
          shared-app-a: rtbassoc-0bbbb22222222222a
        routes:                          # Routes next to the default ones
          private-app:
            - destination: 10.0.0.0/8
              target: tgw-0123456789abcdef0
              externalName: rtb-0bbbbbbbbbbbbbbb1_10.0.0.0/8
        defaultRoutes:
          private-app: false             # A table without the default routes
      flowLogs:                          # The first flow log
        enabled: true
        externalName: fl-0123456789abcdef0
        config: {destination: s3, logDestinationArn: "arn:aws:s3:::example-vpc-flow-logs"}
      additionalFlowLogs:                # Any further ones
        - name: rejected
          externalName: fl-0123456789abcdef1
          config:
            destination: kinesis-data-firehose
            logDestinationArn: arn:aws:firehose:us-east-2:111111111111:deliverystream/rejected
            trafficType: REJECT
      vpcEndpoints:
        - name: s3
          type: Gateway
          serviceName: com.amazonaws.us-east-2.s3
          externalName: vpce-0123456789abcdef0
          routeTables: [private-app]     # By key. An Interface endpoint has subnets, by name
```

An IPv6-only subnet goes in `subnets` with `ipv6.native: true` and its /64 (`ipv6.amazonProvidedCidr` or `ipv6.ulaCidr`), and without a `cidr`.

To move a Network file into the Foundation, copy its `spec` into an entry and change only this:

| In the Network file | In `networks[]` |
|---------------------|-----------------|
| `metadata.name` | `name`. The Network is then called `<foundation name>-<name>`, and so are the resources it names after itself: adjust references to them, such as a layout subnet in `transitGateway.forProvider.subnetIdRefs` |
| `providerConfigRef` | `account`, a name in `spec.accounts`. Omit it for the account of `spec.providerConfigRef` |
| `ipam.ipv4`, `ipam.ipv6Ula` | Without `enabled`: a `poolId` or `poolRef` enables it |

The Network package has to be a release that has these fields. VPC endpoints with `routeTables` or `subnets` need provider-aws-ec2 v2.7.0 or later.

**Network defaults.** `subnetLayout`, `nat`, `flowLogs` and `tags` of a network are completed from `networkDefaults` (and `spec.tags`): what the network states is kept, also when it is `false`, `""` or `{}`, and the defaults fill in only what it does not state. `labels` are completed from `spec.labels` the same way. Lists, such as `subnets`, `additionalFlowLogs` and `vpcEndpoints`, are the network's alone.

## Using Account ProviderConfigs

Foundation creates a ProviderConfig for each account that assumes `OrganizationAccountAccessRole`. Reference accounts by name in downstream resources:

```yaml
apiVersion: ec2.aws.m.upbound.io/v1beta1
kind: VPC
spec:
  providerConfigRef:
    name: acme-prod  # Assumes role into acme-prod account
  forProvider:
    region: us-east-1
    ipv4IpamPoolId: <from-foundation-status>
    ipv4NetmaskLength: 20
```

## Using IPAM Pools

Reference pool IDs from status when creating VPCs:

```yaml
apiVersion: ec2.aws.m.upbound.io/v1beta1
kind: VPC
spec:
  forProvider:
    region: us-east-1
    # IPv4 from IPAM pool
    ipv4IpamPoolId: ipam-pool-abc123  # From status.ipam.pools[name=ipv4].id
    ipv4NetmaskLength: 20
    # IPv6 for dual-stack (optional)
    ipv6IpamPoolId: ipam-pool-xyz789  # From status.ipam.pools[name=ipv6-public].id
    ipv6NetmaskLength: 56
```

## Status

Foundation surfaces status from all components:

```yaml
status:
  ready: true
  organization:
    organizationId: o-abc123
    rootId: r-abc1
  organizationalUnits:
    Workloads/Prod: ou-xxx-prod
    Workloads/NonProd: ou-xxx-nonprod
  accounts:
    - name: acme-prod
      id: "111111111111"
      ready: true
    - name: acme-dev
      id: "222222222222"
      ready: true
  identityCenter:
    ready: true
  ipam:
    ready: true
    id: ipam-12345678
    pools:
      - name: prod-ipv4
        id: ipam-pool-abc123
  networks:
    - name: production
      account: acme-prod
      region: us-east-1
      ready: true
      vpcId: vpc-abc123def
      cidr:
        ipv4: "10.0.0.0/16"
    - name: staging
      account: acme-staging
      region: us-east-1
      ready: true
      vpcId: vpc-def456ghi
      cidr:
        ipv4: "10.16.0.0/16"
```

## Recommendations

### Identity Center

- **Use groups, not direct user assignments** - Easier to manage at scale
- **Short sessions for admin access** - PT2H or less for AdministratorAccess
- **Longer sessions for daily work** - PT8H for developers improves productivity
- **Add guardrails via inline policy** - Deny dangerous actions in PowerUserAccess
- **Federate when ready** - Start with local users, migrate to IdP later

### Organization

- **Management account should only manage the Organization** - Delegate everything else
- **Delegate administration** - Move Identity Center and IPAM to shared-services account
- **Use path-based OUs** - Security, Infrastructure, Workloads/Prod, Workloads/NonProd

### IPAM

- **Start with IPAM early** - Prevents painful migrations later
- **Right-size VPCs** - /20 (4096 IPs) is enough for most workloads, not /16
- **Use allocation rules** - min/max netmask prevents wasteful oversizing
- **Plan for dual-stack** - IPv6 eliminates IP exhaustion concerns
- **Separate pools per environment** - Prod and non-prod don't compete for IP space

### Networks

- **Use networkDefaults** - Define consistent subnet layouts once, override where needed
- **Use poolRef, not poolId** - Reference pools by name for clarity and maintainability
- **Right-size per environment** - Production needs HA NAT and 3 AZs; dev can use 1 AZ with no NAT
- **Omit account for management account** - Networks without `account` target `spec.providerConfigRef`
- **Import existing VPCs** - Use `externalName` and `managementPolicies: ["Observe"]` to adopt VPCs

### IPv6 Pool Sizing Reference

| Level | Netmask | Addresses | Typical Use |
|-------|---------|-----------|-------------|
| IPAM Pool (GUA) | /52 | 16 /56 VPCs | Regional allocation |
| VPC | /56 | 256 /64 subnets | Per-VPC allocation |
| Subnet | /64 | 18 quintillion | Standard subnet size |
| EKS Node Prefix | /80 | ~65k pod IPs | Prefix delegation per node |

## AWS Service Principals

Enable these in `organization.awsServiceAccessPrincipals`. The first three are required for most Organizations:

| Service | Principal | Purpose |
|---------|-----------|---------|
| **IAM** | `iam.amazonaws.com` | Cross-account IAM roles (required) |
| **Identity Center** | `sso.amazonaws.com` | SSO and account assignments (required) |
| **Account Management** | `account.amazonaws.com` | Account lifecycle management (required) |
| IPAM | `ipam.amazonaws.com` | Cross-account IP management |
| CloudTrail | `cloudtrail.amazonaws.com` | Centralized audit logs |
| GuardDuty | `guardduty.amazonaws.com` | Threat detection |
| Security Hub | `securityhub.amazonaws.com` | Security findings |
| Config | `config.amazonaws.com` | Resource compliance |

## References

**Foundation sub-modules:**
- [aws-organization](../aws-organization/README.md) - Organization, OUs, accounts, delegated administrators
- [aws-identity-center](../aws-identity-center/README.md) - SSO groups, users, permission sets, federation
- [aws-ipam](../aws-ipam/README.md) - IP pools, dual-stack IPv6
- [aws-network](../aws-network/README.md) - VPCs, subnets, route tables, NAT gateways

**AWS documentation:**
- [IAM Identity Center](https://docs.aws.amazon.com/singlesignon/latest/userguide/)
- [AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/)
- [Amazon VPC IPAM Best Practices](https://aws.amazon.com/blogs/networking-and-content-delivery/amazon-vpc-ip-address-manager-best-practices/)
- [IPv6 on AWS Whitepaper](https://docs.aws.amazon.com/whitepapers/latest/ipv6-on-aws/ipv6-on-aws.html)
- [Dual-stack IPv6 Architectures](https://aws.amazon.com/blogs/networking-and-content-delivery/dual-stack-ipv6-architectures-for-aws-and-hybrid-networks/)

## Development

```bash
make render-individual     # Stage 1 example
make render-enterprise     # Stage 4 example
make render-with-networks  # Stage 4 example with networks
make render-minimal        # Organization only
make test                  # Run tests
make validate              # Validate compositions
make e2e                   # E2E tests
```

## License

Apache-2.0
