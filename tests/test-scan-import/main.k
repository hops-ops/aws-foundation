import json
import models.ai.com.ops.hops.aws.v1alpha1 as awsv1alpha1
import models.io.upbound.dev.meta.v1alpha1 as metav1alpha1

# =============================================================================
# Unit Tests: importing an existing organization (the shape `hops scan` writes)
# =============================================================================
# One Foundation adopts an existing organization: accounts in OUs and under the
# root, Identity Center, IPAM and RAM shares. These tests pin the places where
# those areas meet:
# - an account under the root is resolved by name exactly like one in an OU
# - everything at once, Observe-only, reaches each child XR unchanged
# - strings stay the strings given in every area
#
# validate is False: every test here renders a child XR with fields that only
# the next child package releases have (Organization spec.accounts,
# IdentityCenter assignments, IPAM scopes[].forProvider, additionalCidrs and
# provisionCidr, RAMShare externalName/forProvider and its IAM and service
# principals, Network additionalFlowLogs, vpcEndpoints and subnets[].ipv6.native).
# Set it to True once those are dependencies.
# Keys in parentheses are JMESPath expressions.

_composition = "apis/foundations/composition.yaml"
_xrd = "apis/foundations/definition.yaml"

_child = "aws.hops.ops.com.ai/v1alpha1"

# The Organization XR as observed: it reports every account, in an OU or not.
_organization = lambda name: str, accounts: [any], extra: {str:} -> any {
    {
        apiVersion = _child
        kind = "Organization"
        metadata = {
            name = name
            annotations = {"crossplane.io/composition-resource-name" = "organization"}
        }
        status = {
            conditions = [{type = "Ready", status = "True"}]
            organizationId = "o-abc123def4"
            managementAccountId = "111111111111"
            rootId = "r-ab12"
            accounts = accounts
        } | extra
    }
}

_ipam = lambda name: str, account: str -> any {
    {
        apiVersion = _child
        kind = "IPAM"
        metadata = {
            name = name
            annotations = {"crossplane.io/composition-resource-name" = "ipam"}
        }
        status = {
            conditions = [{type = "Ready", status = "True"}]
            id = "ipam-0abc123def4567890"
            arn = "arn:aws:ec2::${account}:ipam/ipam-0abc123def4567890"
            pools.ipv4 = [{
                name = "global"
                id = "ipam-pool-0aaa111bbb222ccc3"
                arn = "arn:aws:ec2::${account}:ipam-pool/ipam-pool-0aaa111bbb222ccc3"
                cidr = "10.0.0.0/8"
            }]
        }
    }
}

# A network entry carrying every field an exact import states (the Network XRD's
# forProvider pass-throughs, external names, explicit subnets, IPAM planning).
_network_entry = {
    name = "prod"
    region = "us-east-2"
    managementPolicies = ["Observe"]
    tags = {Team = "payments"}
    ipam = {
        ipv4 = {poolId = "ipam-pool-0aaa111bbb222ccc3", netmaskLength = 16}
        ipv6Gua = {enabled = True, poolId = "ipam-pool-0ddd444eee555fff6", netmaskLength = 56}
        resourcePlanning = {
            providerConfigRef = {name = "network", kind = "ProviderConfig"}
            managementPolicies = ["Observe"]
            ipv4 = {
                enabled = True
                scopeId = "ipam-scope-0aaa111bbb222ccc3"
                externalName = "ipam-pool-0111aaa222bbb333c"
                cidrExternalName = "10.20.0.0/16_ipam-pool-0111aaa222bbb333c"
                forProvider = {tags = {}}
            }
            ipv6 = {
                enabled = True
                scopeId = "ipam-scope-0ddd444eee555fff6"
                externalName = "ipam-pool-0444ddd555eee666f"
                cidrExternalName = "2600:1f16:abc::/56_ipam-pool-0444ddd555eee666f"
                publicIpSource = "amazon"
                forProvider = {tags = {Name = "prod: v6"}}
            }
        }
    }
    vpc = {
        externalName = "vpc-0123456789abcdef0"
        forProvider = {instanceTenancy = "default", tags = {Name = "prod"}}
    }
    subnetLayout = {
        managementPolicies = ["Observe"]
        forProvider = {"private-a" = {tags = {}}}
    }
    subnets = [
        {
            name = "prod-public-a"
            externalName = "subnet-0111111111111111a"
            managementPolicies = ["Observe"]
            cidr = "10.20.0.0/24"
            availabilityZone = "a"
            public = True
            ipv6 = {amazonProvidedCidr = "2600:1f16:abc::/64", assignAddressOnCreation = False}
            forProvider = {mapPublicIpOnLaunch = False, tags = {Name = "prod-public-a", "kubernetes.io/role/elb" = "1"}}
        }
        {
            name = "prod-private-b"
            externalName = "subnet-0444444444444444b"
            cidr = "10.20.32.0/20"
            availabilityZone = "b"
            public = False
            forProvider = {tags = {}}
        }
    ]
    internetGateway = {externalName = "igw-0123456789abcdef0", forProvider = {tags = {Name = "prod"}}}
    egressOnlyInternetGateway = {externalName = "eigw-0123456789abcdef0", forProvider = {tags = {}}}
    nat = {
        enabled = True
        strategy = "SingleAz"
        externalNames = {a = "nat-0ddddddddddddddd0"}
        eipExternalNames = {a = "eipalloc-0eeeeeeeeeeeeeee0"}
        forProvider = {a = {tags = {Name = "prod-nat-a"}}}
        eipForProvider = {a = {tags = {}}}
    }
    routeTables = {
        externalNames = {public = "rtb-0aaaaaaaaaaaaaaa0", "private-b" = "rtb-0ccccccccccccccc2"}
        associationExternalNames = {"prod-public-a" = "rtbassoc-0aaaa11111111111a"}
        forProvider = {public = {tags = {Name = "prod-public"}}}
    }
    transitGateway = {
        enabled = True
        externalName = "tgw-attach-0123456789abcdef0"
        managementPolicies = ["Observe"]
        config = {tgwId = "tgw-0123456789abcdef0"}
        forProvider = {subnetIdRefs = [{name = "prod-private-b"}], tags = {Name = "prod-core"}}
    }
    flowLogs = {
        enabled = True
        externalName = "fl-0123456789abcdef0"
        managementPolicies = ["Observe"]
        config = {destination = "s3", logDestinationArn = "arn:aws:s3:::prod-vpc-flow-logs", trafficType = "ALL"}
        forProvider = {tags = {Name = "prod-flow-logs"}}
    }
}

# One block of the Network spec: exactly the entry's block, no key more.
_same = lambda block: {str:} -> any {
    block | {"(length(keys(@)))" = len(block)}
}

# A field of the rendered spec, compared whole: every nested key and no other.
# (An assertion written as a block accepts further keys below its first level.)
_exactly = lambda field: str, value: any -> {str:} {
    {"(to_string(${field}) == to_string(`${json.encode(value)}`))" = True}
}

# A VPC with every shape beyond the subnet layout: a secondary range, route
# tables shared by key, one that no subnet uses, static routes, a table without
# default routes, a transit gateway attachment, a second and third flow log, and
# VPC endpoints. Fields with a schema default are stated, so that the Network
# gets the entry's own JSON.
_shapes = {
    vpc = {
        cidr = "10.60.0.0/16"
        externalName = "vpc-0123456789abcdef0"
        secondaryCidrs = [
            {name = "pods", cidr = "100.64.0.0/16", externalName = "vpc-cidr-assoc-0123456789abcdef0"}
            {name = "burst", ipamPoolId = "ipam-pool-0aaa111bbb222ccc3", netmaskLength = 20}
        ]
        forProvider = {tags = {}}
    }
    subnets = [
        {name = "shapes-app-a", externalName = "subnet-0222222222222222a", cidr = "10.60.16.0/20", availabilityZone = "a", public = False, routeTable = "app", forProvider = {tags = {}}}
        {name = "shapes-app-b", externalName = "subnet-0333333333333333b", cidr = "10.60.32.0/20", availabilityZone = "b", public = False, routeTable = "app", forProvider = {tags = {}}}
        # A key that YAML would read as a number.
        {name = "shapes-db-a", externalName = "subnet-0444444444444444a", cidr = "10.60.48.0/24", availabilityZone = "a", public = False, routeTable = "007", forProvider = {tags = {}}}
        {name = "shapes-pods-b", externalName = "subnet-0555555555555555b", cidr = "100.64.0.0/18", availabilityZone = "b", public = False, forProvider = {tags = {}}}
    ]
    routeTables = {
        additionalKeys = ["private-0ccccccccccccccc2", "public"]
        managementPolicies = ["Observe"]
        externalNames = {"private-app" = "rtb-0bbbbbbbbbbbbbbb1", "private-007" = "rtb-0ccccccccccccccc2"}
        associationExternalNames = {"shapes-app-a" = "rtbassoc-0bbbb22222222222a"}
        forProvider = {"private-app" = {tags = {Name = "app: shared"}}, "private-007" = {tags = {}}}
        routes = {
            "private-app" = [
                {destination = "10.0.0.0/8", target = "tgw-0123456789abcdef0", externalName = "rtb-0bbbbbbbbbbbbbbb1_10.0.0.0/8"}
                {destination = "2600:1f16:def::/56", target = "pcx-0123456789abcdef0"}
                {destination = "::/0", forProvider = {vpcEndpointIdRef = {name = "inspection"}}}
            ]
            "private-0ccccccccccccccc2" = [{destination = "pl-0123456789abcdef0", target = "eni-0123456789abcdef0"}]
        }
        defaultRoutes = {"private-007" = False, "private-0ccccccccccccccc2" = True}
    }
    transitGateway = {
        enabled = True
        externalName = "tgw-attach-0123456789abcdef0"
        config = {tgwId = "tgw-0123456789abcdef0", routeTablePropagation = False}
        forProvider = {subnetIdRefs = [{name = "shapes-app-a"}], tags = {}}
    }
    additionalFlowLogs = [
        {
            name = "rejected"
            externalName = "fl-0123456789abcdef1"
            managementPolicies = ["Observe"]
            config = {
                destination = "cloudwatch"
                logDestinationArn = "arn:aws:logs:us-east-2:111111111111:log-group:rejected"
                iamRoleArn = "arn:aws:iam::111111111111:role/flow-logs"
                trafficType = "REJECT"
            }
            forProvider = {maxAggregationInterval = 60, logFormat = "$" + "{version} $" + "{vpc-id}", tags = {Name = "rejected: 60s"}}
        }
        {
            name = "stream"
            externalName = "fl-0123456789abcdef2"
            config = {destination = "kinesis-data-firehose", logDestinationArn = "arn:aws:firehose:us-east-2:111111111111:deliverystream/flow-logs", trafficType = "ALL"}
            forProvider = {tags = {}}
        }
    ]
    vpcEndpoints = [
        {
            name = "s3"
            type = "Gateway"
            serviceName = "com.amazonaws.us-east-2.s3"
            externalName = "vpce-0123456789abcdef0"
            routeTables = ["private-app", "private-0ccccccccccccccc2"]
            forProvider = {policy = "{\"Version\":\"2008-10-17\",\"Statement\":[]}", tags = {}}
        }
        {
            name = "ecr-api"
            type = "Interface"
            serviceName = "com.amazonaws.us-east-2.ecr.api"
            externalName = "vpce-0123456789abcdef1"
            managementPolicies = ["Observe"]
            subnets = ["shapes-app-a", "shapes-app-b"]
            securityGroupIds = ["sg-0123456789abcdef0"]
            # Off, as in AWS.
            privateDnsEnabled = False
            forProvider = {ipAddressType = "ipv4", tags = {Name = "ecr-api"}}
        }
    ]
}

# One IPv6-only subnet among others. They have the type that `make build` generates
# from the XRD, so a field the XRD lacks fails here: the API server drops such a
# field, a render does not. As in _shapes, fields with a schema default are stated.
_ipv6_only_subnets: [awsv1alpha1.AwsHopsOpsComAiV1alpha1FoundationSpecNetworksItems0SubnetsItems0] = [
    {name = "v6-app-a", externalName = "subnet-0111111111111111a", cidr = "10.70.0.0/20", availabilityZone = "a", public = False, ipv6 = {amazonProvidedCidr = "2600:1f16:abc::/64"}}
    {name = "v6-pods-a", externalName = "subnet-0222222222222222a", availabilityZone = "a", public = False, routeTable = "pods", ipv6 = {native = True, amazonProvidedCidr = "2600:1f16:abc:1::/64", assignAddressOnCreation = False}, forProvider = {enableDns64 = True, tags = {}}}
    {name = "v6-db-a", externalName = "subnet-0333333333333333a", cidr = "10.70.16.0/24", availabilityZone = "a", public = False}
]

_policy_content = "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"DenyLeave\",\"Effect\":\"Deny\",\"Action\":\"organizations:LeaveOrganization\",\"Resource\":\"*\"}]}"

_policies = [
    {
        name = "deny-leave"
        externalName = "p-abcd1234"
        type = "SERVICE_CONTROL_POLICY"
        content = _policy_content
        forProvider = {name = "Deny: leave organization", description = "", tags = {}}
        attachments = {
            root = True
            organizationalUnits = ["Workloads/Prod"]
            accounts = ["prod", "legacy"]
            targetIds = ["555555555555"]
        }
    }
    {
        name = "tag-policy"
        externalName = "p-tag00001"
        type = "TAG_POLICY"
        content = "{\"tags\":{}}"
        forProvider = {tags = {CostCenter = "1234"}}
    }
]

_pools_with_and_without_cidrs = {
    ipv4 = [{
        name = "euw1"
        cidr = "10.16.0.0/12"
        additionalCidrs = [{name = "10-32-0-0-12", cidr = "10.32.0.0/12", externalName = "10.32.0.0/12_ipam-pool-0aaa111bbb222ccc3"}]
    }]
    ipv6.gua = [{name = "byoip-v6", publicIpSource = "byoip", provisionCidr = False, forProvider = {awsService = ""}}]
}

_items = [
    # =========================================================================
    # An account under the root, referenced by name everywhere
    # =========================================================================
    # `legacy` has no `ou`. It is passed to the Organization's root-level
    # accounts, and its name resolves to its account ID as an Identity Center
    # assignment target, as a RAM share principal, and as the account (and
    # ProviderConfig) of a network and of the IPAM.

    metav1alpha1.CompositionTest{
        metadata.name = "test-root-account-referenced-by-name"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "root-refs"
                spec = {
                    managementPolicies = ["Observe"]
                    region = "us-east-1"
                    organizationalUnits = [{path = "Workloads"}]
                    accounts = [
                        {name = "prod", email = "prod@test.com", ou = "Workloads", externalName = "333333333333"}
                        {name = "legacy", email = "legacy@test.com", externalName = "444444444444"}
                    ]
                    identityCenter = {
                        identityStoreId = "d-test123"
                        instanceArn = "arn:aws:sso:::instance/ssoins-test"
                        groups = [{name = "admins"}]
                        permissionSets = [
                            {
                                name = "Listed"
                                assignments = [
                                    {accountId = "legacy", principal = {type = "GROUP", name = "admins"}}
                                    {accountId = "prod", principal = {type = "GROUP", name = "admins"}}
                                ]
                            }
                            {
                                name = "Grid"
                                assignToGroups = ["admins"]
                                assignToAccounts = ["legacy", "prod"]
                            }
                        ]
                    }
                    ipam = {
                        providerConfigRef = {name = "legacy"}
                        pools.ipv4 = [{name = "global", cidr = "10.0.0.0/8"}]
                    }
                    networks = [{name = "legacy-vpc", account = "legacy", region = "us-east-1"}]
                    ramShares = [{
                        name = "pools"
                        resources = [{name = "global", ipamPoolRef = "global"}]
                        principals = [{name = "legacy", type = "account", accountRef = "legacy"}]
                    }]
                }
            }
            observedResources = [
                _organization("root-refs", [
                    {name = "prod", id = "333333333333", ready = True}
                    {name = "legacy", id = "444444444444", ready = True}
                ], {})
                _ipam("root-refs-ipam", "444444444444")
            ]
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "root-refs"
                    spec.accounts = [{name = "legacy", email = "legacy@test.com", externalName = "444444444444"}]
                    spec.organizationalUnits = [{
                        path = "Workloads"
                        accounts = [{name = "prod", email = "prod@test.com", externalName = "333333333333"}]
                    }]
                }
                {
                    apiVersion = _child
                    kind = "IdentityCenter"
                    metadata.name = "root-refs-identity-center"
                    spec.permissionSets = [
                        {
                            name = "Listed"
                            assignments = [
                                {accountId = "444444444444", principal = {type = "GROUP", name = "admins"}}
                                {accountId = "333333333333", principal = {type = "GROUP", name = "admins"}}
                            ]
                        }
                        {
                            name = "Grid"
                            assignToGroups = ["admins"]
                            assignToAccounts = ["444444444444", "333333333333"]
                        }
                    ]
                }
                {
                    apiVersion = _child
                    kind = "IPAM"
                    metadata.name = "root-refs-ipam"
                    spec.providerConfigRef = {name = "legacy", kind = "ProviderConfig"}
                }
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "root-refs-legacy-vpc"
                    spec.providerConfigRef = {name = "legacy", kind = "ProviderConfig"}
                }
                {
                    apiVersion = _child
                    kind = "RAMShare"
                    metadata.name = "root-refs-pools"
                    spec.principals = [{name = "legacy", type = "account", id = "444444444444"}]
                    spec.resources = [{
                        name = "global"
                        arn = "arn:aws:ec2::444444444444:ipam-pool/ipam-pool-0aaa111bbb222ccc3"
                    }]
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "root-refs-pc-legacy"
                    spec.forProvider.manifest = {
                        kind = "ProviderConfig"
                        metadata.name = "legacy"
                        spec.assumeRoleChain = [
                            {roleARN = "arn:aws:iam::444444444444:role/OrganizationAccountAccessRole"}
                        ]
                    }
                }
            ]
        }
    }

    # =========================================================================
    # Each account's ProviderConfig carries its own account-name label
    # =========================================================================
    # The label is per ProviderConfig. It must not stick to the Foundation's
    # labels: the second account would get the first account's name, and every
    # Network and RAMShare would get it too.

    metav1alpha1.CompositionTest{
        metadata.name = "test-account-name-label-is-per-providerconfig"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "labels"
                spec = {
                    managementPolicies = ["Observe"]
                    region = "us-east-1"
                    labels = {team = "platform"}
                    organizationalUnits = [{path = "Workloads"}]
                    accounts = [
                        {name = "prod", email = "prod@test.com", ou = "Workloads"}
                        {name = "legacy", email = "legacy@test.com"}
                    ]
                    networks = [{name = "legacy-vpc", account = "legacy", region = "us-east-1"}]
                    ramShares = [{
                        name = "pools"
                        resources = [{name = "pool", arn = "arn:aws:ec2::444444444444:ipam-pool/ipam-pool-0abc"}]
                        principals = [{name = "prod", type = "account", accountRef = "prod"}]
                    }]
                }
            }
            observedResources = [
                _organization("labels", [
                    {name = "prod", id = "333333333333", ready = True}
                    {name = "legacy", id = "444444444444", ready = True}
                ], {})
            ]
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "labels-pc-prod"
                    spec.forProvider.manifest.metadata.labels = {
                        "hops.ops.com.ai/account-name" = "prod"
                        "hops.ops.com.ai/foundation" = "labels"
                        team = "platform"
                    }
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "labels-pc-legacy"
                    spec.forProvider.manifest.metadata.labels = {
                        "hops.ops.com.ai/account-name" = "legacy"
                        "hops.ops.com.ai/foundation" = "labels"
                        team = "platform"
                    }
                }
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "labels-legacy-vpc"
                    spec = {
                        labels.team = "platform"
                        "(contains(keys(labels), 'hops.ops.com.ai/account-name'))" = False
                    }
                }
                {
                    apiVersion = _child
                    kind = "RAMShare"
                    metadata.name = "labels-pools"
                    spec = {
                        labels.team = "platform"
                        "(contains(keys(labels), 'hops.ops.com.ai/account-name'))" = False
                    }
                }
            ]
        }
    }

    # =========================================================================
    # Everything at once, Observe-only
    # =========================================================================
    # Organization + accounts in OUs + an account under the root + Identity
    # Center (assignments that are not a grid, exact tags, empty description)
    # + IPAM in a member account with a custom scope + an imported RAM share.
    # Every child XR is Observe-only and gets what was given. The member
    # ProviderConfigs are the one thing the Foundation creates: they live in
    # the control plane, not in AWS, and nothing else can reach the accounts.

    metav1alpha1.CompositionTest{
        metadata.name = "test-import-everything-observe-only"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "acme"
                spec = {
                    managementPolicies = ["Observe"]
                    providerConfigRef = {name = "aws-management", kind = "ProviderConfig"}
                    region = "us-east-1"
                    organization = {
                        externalName = "o-abc123def4"
                        managementPolicies = ["Observe"]
                        awsServiceAccessPrincipals = ["ipam.amazonaws.com", "sso.amazonaws.com"]
                    }
                    organizationalUnits = [
                        {path = "Infrastructure", externalName = "ou-ab12-infra001"}
                        {path = "Workloads", externalName = "ou-ab12-work0001"}
                    ]
                    accounts = [
                        {name = "network", email = "network@test.com", ou = "Infrastructure", externalName = "222222222222"}
                        {name = "prod", email = "prod@test.com", ou = "Workloads", externalName = "333333333333"}
                        {name = "legacy", email = "legacy@test.com", externalName = "444444444444"}
                    ]
                    delegatedAdministrators = [{servicePrincipal = "ipam.amazonaws.com", account = "network"}]
                    identityCenter = {
                        identityStoreId = "d-test123"
                        instanceArn = "arn:aws:sso:::instance/ssoins-test"
                        groups = [{
                            name = "admins"
                            externalName = "94482488-3041-7026-18f3-be45837cd0e4"
                            forProvider = {description = "Synced from Okta"}
                        }]
                        permissionSets = [{
                            name = "Admin"
                            description = ""
                            externalName = "arn:aws:sso:::permissionSet/ssoins-test/ps-1,arn:aws:sso:::instance/ssoins-test"
                            forProvider = {tags = {CostCenter = "1234"}}
                            assignments = [
                                {accountId = "legacy", principal = {type = "GROUP", name = "admins"}}
                                {accountId = "network", principal = {type = "GROUP", id = "44b8f4e8-20a1-7095-6b7c-8d9e0f1a2b3c"}}
                            ]
                        }]
                    }
                    ipam = {
                        externalName = "ipam-0abc123def4567890"
                        providerConfigRef = {name = "network", kind = "ProviderConfig"}
                        operatingRegions = ["us-east-1"]
                        forProvider = {description = "", tags = {Name = "acme"}}
                        scopes = [{
                            name = "lab"
                            externalName = "ipam-scope-0abc123def4567890"
                            forProvider = {description = "Lab", tags = {}}
                        }]
                        pools.ipv4 = [
                            {name = "global", externalName = "ipam-pool-0aaa111bbb222ccc3", cidr = "10.0.0.0/8"}
                            {name = "lab", scopeRef = "lab", externalName = "ipam-pool-0ddd444eee555fff6", cidr = "10.0.0.0/16"}
                        ]
                    }
                    ramShares = [{
                        name = "ipam-pools"
                        externalName = "arn:aws:ram:us-east-1:222222222222:resource-share/7ab73972-b505-7e2a-911a-1b0e6a4c5d3f"
                        shareName = "ipam pools"
                        providerConfigRef = {name = "network", kind = "ProviderConfig"}
                        forProvider = {tags = {Owner = "network"}}
                        resources = [{name = "global", ipamPoolRef = "global"}]
                        principals = [
                            {name = "legacy", type = "account", accountRef = "legacy"}
                            {name = "workloads", type = "organizationalUnit", ouRef = "Workloads"}
                        ]
                    }]
                }
            }
            observedResources = [
                _organization("acme", [
                    {name = "network", id = "222222222222", ready = True}
                    {name = "prod", id = "333333333333", ready = True}
                    {name = "legacy", id = "444444444444", ready = True}
                ], {organizationalUnits = {Infrastructure = "ou-ab12-infra001", Workloads = "ou-ab12-work0001"}})
                _ipam("acme-ipam", "222222222222")
            ]
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "acme"
                    spec = {
                        managementPolicies = ["Observe"]
                        externalName = "o-abc123def4"
                        providerConfigRef = {name = "aws-management", kind = "ProviderConfig"}
                        organization = {
                            managementPolicies = ["Observe"]
                            awsServiceAccessPrincipals = ["ipam.amazonaws.com", "sso.amazonaws.com"]
                        }
                        organizationalUnits = [
                            {
                                path = "Infrastructure"
                                externalName = "ou-ab12-infra001"
                                accounts = [{name = "network", email = "network@test.com", externalName = "222222222222"}]
                            }
                            {
                                path = "Workloads"
                                externalName = "ou-ab12-work0001"
                                accounts = [{name = "prod", email = "prod@test.com", externalName = "333333333333"}]
                            }
                        ]
                        accounts = [{name = "legacy", email = "legacy@test.com", externalName = "444444444444"}]
                        delegatedAdministrators = [{servicePrincipal = "ipam.amazonaws.com", accountRef.name = "network"}]
                    }
                }
                {
                    apiVersion = _child
                    kind = "IdentityCenter"
                    metadata.name = "acme-identity-center"
                    spec = {
                        managementPolicies = ["Observe"]
                        providerConfigRef = {name = "aws-management", kind = "ProviderConfig"}
                        groups = [{
                            name = "admins"
                            externalName = "94482488-3041-7026-18f3-be45837cd0e4"
                            forProvider = {description = "Synced from Okta"}
                        }]
                        permissionSets = [{
                            name = "Admin"
                            description = ""
                            externalName = "arn:aws:sso:::permissionSet/ssoins-test/ps-1,arn:aws:sso:::instance/ssoins-test"
                            forProvider = {tags = {CostCenter = "1234"}}
                            "(length(keys(forProvider.tags)))" = 1
                            "(contains(keys(@), 'tags'))" = False
                            assignments = [
                                {accountId = "444444444444", principal = {type = "GROUP", name = "admins"}}
                                {accountId = "222222222222", principal = {type = "GROUP", id = "44b8f4e8-20a1-7095-6b7c-8d9e0f1a2b3c"}}
                            ]
                            "(contains(keys(@), 'assignToAccounts'))" = False
                        }]
                    }
                }
                {
                    apiVersion = _child
                    kind = "IPAM"
                    metadata.name = "acme-ipam"
                    spec = {
                        managementPolicies = ["Observe"]
                        externalName = "ipam-0abc123def4567890"
                        providerConfigRef = {name = "network", kind = "ProviderConfig"}
                        forProvider = {description = "", tags = {Name = "acme"}}
                        scopes = [{
                            name = "lab"
                            externalName = "ipam-scope-0abc123def4567890"
                            forProvider = {description = "Lab"}
                            "(length(keys(forProvider.tags)))" = 0
                        }]
                        pools.ipv4 = [
                            {name = "global", externalName = "ipam-pool-0aaa111bbb222ccc3", cidr = "10.0.0.0/8"}
                            {name = "lab", scopeRef = "lab", externalName = "ipam-pool-0ddd444eee555fff6", cidr = "10.0.0.0/16"}
                        ]
                    }
                }
                {
                    apiVersion = _child
                    kind = "RAMShare"
                    metadata.name = "acme-ipam-pools"
                    spec = {
                        managementPolicies = ["Observe"]
                        externalName = "arn:aws:ram:us-east-1:222222222222:resource-share/7ab73972-b505-7e2a-911a-1b0e6a4c5d3f"
                        name = "ipam pools"
                        providerConfigRef = {name = "network", kind = "ProviderConfig"}
                        forProvider = {tags = {Owner = "network"}}
                        resources = [{
                            name = "global"
                            arn = "arn:aws:ec2::222222222222:ipam-pool/ipam-pool-0aaa111bbb222ccc3"
                        }]
                        principals = [
                            {name = "legacy", type = "account", id = "444444444444"}
                            {
                                name = "workloads"
                                type = "organizationalUnit"
                                arn = "arn:aws:organizations::111111111111:ou/o-abc123def4/ou-ab12-work0001"
                            }
                        ]
                    }
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "acme-pc-legacy"
                    spec = {
                        managementPolicies = ["*"]
                        forProvider.manifest = {
                            kind = "ProviderConfig"
                            metadata.name = "legacy"
                            spec.assumeRoleChain = [
                                {roleARN = "arn:aws:iam::444444444444:role/OrganizationAccountAccessRole"}
                            ]
                        }
                    }
                }
                {
                    apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                    kind = "Foundation"
                    metadata.name = "acme"
                    status.accounts = [
                        {name = "network", id = "222222222222", ready = True, providerConfigName = "network"}
                        {name = "prod", id = "333333333333", ready = True, providerConfigName = "prod"}
                        {name = "legacy", id = "444444444444", ready = True, providerConfigName = "legacy"}
                    ]
                }
            ]
        }
    }

    # =========================================================================
    # Strings containing ": " render in every area
    # =========================================================================
    # Live values are free text. A ": " inside an unquoted YAML value breaks
    # the whole render, so one such string per area is enough to pin it.

    metav1alpha1.CompositionTest{
        metadata.name = "test-colon-strings-render-in-every-area"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "colons"
                spec = {
                    managementPolicies = ["Observe"]
                    region = "us-east-1"
                    tags = {Owner = "Team: Platform"}
                    organizationalUnits = [{path = "Workloads"}]
                    accounts = [
                        {name = "prod", email = "prod@test.com", ou = "Workloads", tags = {Note = "Prod: payments"}}
                        {name = "legacy", email = "legacy@test.com", tags = {Note = "Legacy: do not touch"}}
                    ]
                    identityCenter = {
                        identityStoreId = "d-test123"
                        instanceArn = "arn:aws:sso:::instance/ssoins-test"
                        relayState = "https://example.com/start?x=a: b"
                        groups = [{name = "Ops: On-Call", description = "Pager: yes"}]
                        permissionSets = [{
                            name = "Admin"
                            description = "Break-glass: prod"
                            assignments = [{accountId = "legacy", principal = {type = "GROUP", name = "Ops: On-Call"}}]
                        }]
                    }
                    ipam = {
                        forProvider = {description = "Acme: address plan"}
                        scopes = [{name = "lab", description = "Lab: overlaps on purpose"}]
                        pools.ipv4 = [{name = "global", cidr = "10.0.0.0/8", description = "All of Acme: 10/8"}]
                    }
                    networks = [{name = "legacy-vpc", account = "legacy", region = "us-east-1", tags = {Purpose = "Legacy: frozen"}}]
                    ramShares = [{
                        name = "pools"
                        shareName = "Network: IPAM pools"
                        tags = {Purpose = "Share: pools"}
                        forProvider = {tags = {Owner = "Team: Network"}}
                        resources = [{name = "global", ipamPoolRef = "global"}]
                        principals = [{name = "legacy", type = "account", accountRef = "legacy"}]
                    }]
                }
            }
            observedResources = [
                _organization("colons", [
                    {name = "prod", id = "333333333333", ready = True}
                    {name = "legacy", id = "444444444444", ready = True}
                ], {})
                _ipam("colons-ipam", "444444444444")
            ]
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "colons"
                    spec.tags.Owner = "Team: Platform"
                    spec.organizationalUnits = [{
                        path = "Workloads"
                        accounts = [{name = "prod", tags = {Note = "Prod: payments"}}]
                    }]
                    spec.accounts = [{name = "legacy", tags = {Note = "Legacy: do not touch"}}]
                }
                {
                    apiVersion = _child
                    kind = "IdentityCenter"
                    metadata.name = "colons-identity-center"
                    spec.identityCenter.relayState = "https://example.com/start?x=a: b"
                    spec.groups = [{name = "Ops: On-Call", description = "Pager: yes"}]
                    spec.permissionSets = [{
                        name = "Admin"
                        description = "Break-glass: prod"
                        assignments = [{accountId = "444444444444", principal = {type = "GROUP", name = "Ops: On-Call"}}]
                    }]
                }
                {
                    apiVersion = _child
                    kind = "IPAM"
                    metadata.name = "colons-ipam"
                    spec.forProvider = {description = "Acme: address plan"}
                    spec.scopes = [{name = "lab", description = "Lab: overlaps on purpose"}]
                    spec.pools.ipv4 = [{name = "global", description = "All of Acme: 10/8"}]
                }
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "colons-legacy-vpc"
                    spec.tags = {Owner = "Team: Platform", Purpose = "Legacy: frozen"}
                }
                {
                    apiVersion = _child
                    kind = "RAMShare"
                    metadata.name = "colons-pools"
                    spec.name = "Network: IPAM pools"
                    spec.tags = {Owner = "Team: Platform", Purpose = "Share: pools"}
                    spec.forProvider = {tags = {Owner = "Team: Network"}}
                }
                {
                    apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                    kind = "Foundation"
                    metadata.name = "colons"
                    status.identityCenter.groups = [{name = "Ops: On-Call"}]
                }
            ]
        }
    }

    # =========================================================================
    # Names and IDs that look like numbers stay strings in every area
    # =========================================================================
    # A ProviderConfig named after an account ID, an OU or account named like a
    # year, and an account ID with leading zeros are all strings. Unquoted,
    # YAML reads them as numbers (012345670123 even as octal), which the child
    # XRs reject and which puts a wrong account ID in status.

    metav1alpha1.CompositionTest{
        metadata.name = "test-numeric-looking-names-and-ids-stay-strings"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "numbers"
                spec = {
                    managementPolicies = ["Observe"]
                    region = "us-east-1"
                    providerConfigRef = {name = "123456789012"}
                    organizationalUnits = [{path = "2024"}]
                    accounts = [
                        {name = "2024", email = "prod@test.com", ou = "2024"}
                        {name = "007", email = "legacy@test.com"}
                    ]
                    delegatedAdministrators = [{servicePrincipal = "ipam.amazonaws.com", account = "007"}]
                    identityCenter = {
                        identityStoreId = "d-test123"
                        instanceArn = "arn:aws:sso:::instance/ssoins-test"
                        permissionSets = [{
                            name = "Admin"
                            assignments = [{accountId = "007", principal = {type = "GROUP", id = "44b8f4e8-20a1-7095-6b7c-8d9e0f1a2b3c"}}]
                        }]
                    }
                    ipam = {pools.ipv4 = [{name = "10", cidr = "10.0.0.0/8"}]}
                    networks = [
                        {name = "1", account = "007", region = "us-east-1"}
                        {name = "2", region = "us-east-1"}
                    ]
                    ramShares = [{
                        name = "3"
                        resources = [{name = "10", arn = "arn:aws:ec2::012345670123:ipam-pool/ipam-pool-0abc"}]
                        principals = [{name = "007", type = "account", accountRef = "007"}]
                    }]
                }
            }
            observedResources = [
                _organization("numbers", [
                    {name = "2024", id = "333333333333", ready = True}
                    {name = "007", id = "012345670123", ready = True}
                ], {organizationalUnits = {"2024" = "ou-ab12-20240001"}})
            ]
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "numbers"
                    spec.providerConfigRef = {name = "123456789012", kind = "ProviderConfig"}
                    spec.organizationalUnits = [{path = "2024", accounts = [{name = "2024"}]}]
                    spec.accounts = [{name = "007"}]
                    spec.delegatedAdministrators = [{accountRef.name = "007"}]
                }
                {
                    apiVersion = _child
                    kind = "IdentityCenter"
                    metadata.name = "numbers-identity-center"
                    spec.providerConfigRef = {name = "123456789012", kind = "ProviderConfig"}
                    spec.permissionSets = [{name = "Admin", assignments = [{accountId = "012345670123"}]}]
                }
                {
                    apiVersion = _child
                    kind = "IPAM"
                    metadata.name = "numbers-ipam"
                    spec.providerConfigRef = {name = "123456789012", kind = "ProviderConfig"}
                    spec.pools.ipv4 = [{name = "10"}]
                }
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "numbers-1"
                    spec.providerConfigRef = {name = "007", kind = "ProviderConfig"}
                }
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "numbers-2"
                    spec.providerConfigRef = {name = "123456789012", kind = "ProviderConfig"}
                }
                {
                    apiVersion = _child
                    kind = "RAMShare"
                    metadata.name = "numbers-3"
                    spec.providerConfigRef = {name = "123456789012", kind = "ProviderConfig"}
                    spec.resources = [{name = "10"}]
                    spec.principals = [{name = "007", type = "account", id = "012345670123"}]
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "numbers-pc-007"
                    spec.forProvider.manifest = {
                        metadata.name = "007"
                        spec.assumeRoleChain = [
                            {roleARN = "arn:aws:iam::012345670123:role/OrganizationAccountAccessRole"}
                        ]
                    }
                }
                {
                    apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                    kind = "Foundation"
                    metadata.name = "numbers"
                    status.organizationalUnits = {"2024" = "ou-ab12-20240001"}
                    status.accounts = [
                        {name = "2024", id = "333333333333", providerConfigName = "2024"}
                        {name = "007", id = "012345670123", providerConfigName = "007"}
                    ]
                    status.ipam.pools = [{name = "10"}]
                    status.networks = [{name = "1", account = "007"}, {name = "2", account = "management"}]
                    status.ramShares = [{name = "3"}]
                }
            ]
        }
    }
    # =========================================================================
    # The organization as it is: AWS names, exact tags, policy types, delegates
    # =========================================================================
    # What AWS holds is rarely what the packages would write: account names have
    # capitals and spaces, OUs and accounts carry their own tags (or none), only
    # some policy types are enabled, and a delegated administrator may be an
    # account that is not in the spec. `forProvider` states those values; the
    # Foundation hands them to the Organization untouched.

    metav1alpha1.CompositionTest{
        metadata.name = "test-import-account-aws-name-in-ou-and-at-root"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "names"
                spec = {
                    managementPolicies = ["Observe"]
                    organizationalUnits = [{path = "Security", externalName = "ou-ab12-security"}]
                    accounts = [
                        {
                            name = "audit"
                            email = "aws+audit@test.com"
                            ou = "Security"
                            externalName = "222222222222"
                            forProvider.name = "Audit: Log Archive #1"
                        }
                        {
                            name = "legacy"
                            email = "aws+legacy@test.com"
                            externalName = "444444444444"
                            forProvider.name = "Legacy Billing (2019)"
                        }
                        # No forProvider: nothing is passed on, the account is named after its key
                        {name = "plain", email = "plain@test.com", ou = "Security"}
                    ]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "names"
                    spec = {
                        organizationalUnits = [{
                            path = "Security"
                            externalName = "ou-ab12-security"
                            accounts = [
                                {
                                    name = "audit"
                                    email = "aws+audit@test.com"
                                    externalName = "222222222222"
                                    forProvider = {
                                        name = "Audit: Log Archive #1"
                                        "(length(keys(@)))" = 1
                                    }
                                }
                                {
                                    name = "plain"
                                    email = "plain@test.com"
                                    "(contains(keys(@), 'forProvider'))" = False
                                }
                            ]
                        }]
                        accounts = [{
                            name = "legacy"
                            email = "aws+legacy@test.com"
                            externalName = "444444444444"
                            forProvider = {
                                name = "Legacy Billing (2019)"
                                "(length(keys(@)))" = 1
                            }
                        }]
                        # Not stated: the Organization keeps its own defaults
                        organization = {
                            "(contains(keys(@), 'featureSet'))" = False
                            "(contains(keys(@), 'enabledPolicyTypes'))" = False
                        }
                    }
                }
            ]
        }
    }

    metav1alpha1.CompositionTest{
        metadata.name = "test-import-exact-tags-on-accounts-and-ous"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "tags"
                spec = {
                    managementPolicies = ["Observe"]
                    tags = {team = "platform"}
                    organizationalUnits = [
                        # {} is a statement: this OU has no tags in AWS
                        {path = "Security", externalName = "ou-ab12-security", forProvider.tags = {}}
                        {path = "Workloads", externalName = "ou-ab12-workloads", forProvider.tags = {Owner = "Team: Payments"}}
                    ]
                    accounts = [
                        {name = "audit", email = "audit@test.com", ou = "Security", externalName = "222222222222", forProvider.tags = {}}
                        {name = "prod", email = "prod@test.com", ou = "Workloads", externalName = "333333333333", forProvider.tags = {Environment = "prod"}}
                        {name = "legacy", email = "legacy@test.com", externalName = "444444444444", forProvider.tags = {}}
                    ]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "tags"
                    spec = {
                        organizationalUnits = [
                            {
                                path = "Security"
                                forProvider = {
                                    "(length(keys(tags)))" = 0
                                    "(length(keys(@)))" = 1
                                }
                                accounts = [{
                                    name = "audit"
                                    forProvider = {
                                        "(length(keys(tags)))" = 0
                                        "(length(keys(@)))" = 1
                                    }
                                }]
                            }
                            {
                                path = "Workloads"
                                forProvider = {
                                    tags = {Owner = "Team: Payments"}
                                    "(length(keys(tags)))" = 1
                                    "(length(keys(@)))" = 1
                                }
                                accounts = [{
                                    name = "prod"
                                    forProvider = {
                                        tags = {Environment = "prod"}
                                        "(length(keys(tags)))" = 1
                                        "(length(keys(@)))" = 1
                                    }
                                }]
                            }
                        ]
                        accounts = [{
                            name = "legacy"
                            forProvider = {
                                "(length(keys(tags)))" = 0
                                "(length(keys(@)))" = 1
                            }
                        }]
                    }
                }
            ]
        }
    }

    metav1alpha1.CompositionTest{
        metadata.name = "test-import-one-enabled-policy-type"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "one-type"
                spec = {
                    managementPolicies = ["Observe"]
                    organization = {
                        externalName = "o-abc123def4"
                        featureSet = "ALL"
                        enabledPolicyTypes = ["SERVICE_CONTROL_POLICY"]
                    }
                    organizationalUnits = [{path = "Security"}]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "one-type"
                    spec.organization = {
                        managementPolicies = ["Observe"]
                        featureSet = "ALL"
                        enabledPolicyTypes = ["SERVICE_CONTROL_POLICY"]
                        "(length(keys(@)))" = 3
                    }
                }
            ]
        }
    }

    # An empty list is a statement too: no policy type is enabled. It must reach
    # the Organization as [], not be dropped in favour of the four defaults.
    metav1alpha1.CompositionTest{
        metadata.name = "test-import-no-enabled-policy-types"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "no-types"
                spec = {
                    managementPolicies = ["Observe"]
                    organization = {
                        externalName = "o-abc123def4"
                        featureSet = "CONSOLIDATED_BILLING"
                        enabledPolicyTypes = []
                        awsServiceAccessPrincipals = []
                    }
                    organizationalUnits = [{path = "Security"}]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "no-types"
                    spec.organization = {
                        managementPolicies = ["Observe"]
                        featureSet = "CONSOLIDATED_BILLING"
                        enabledPolicyTypes = []
                        # An empty list of principals is the Organization's default: left out
                        "(length(keys(@)))" = 3
                    }
                }
            ]
        }
    }

    # A delegated administrator is an account of this Foundation (by name) or
    # any other account (by ID).
    metav1alpha1.CompositionTest{
        metadata.name = "test-import-delegated-administrators"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "delegates"
                spec = {
                    managementPolicies = ["Observe"]
                    accounts = [{name = "network", email = "network@test.com", externalName = "222222222222"}]
                    delegatedAdministrators = [
                        {servicePrincipal = "ipam.amazonaws.com", account = "network"}
                        {servicePrincipal = "guardduty.amazonaws.com", accountId = "012345670123"}
                    ]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "delegates"
                    spec.delegatedAdministrators = [
                        {
                            servicePrincipal = "ipam.amazonaws.com"
                            accountRef.name = "network"
                            "(length(keys(@)))" = 2
                        }
                        {
                            servicePrincipal = "guardduty.amazonaws.com"
                            accountId = "012345670123"
                            "(length(keys(@)))" = 2
                        }
                    ]
                }
            ]
        }
    }

    # The whole organization part at once: the Organization XR carries exactly
    # what was stated, field for field.
    metav1alpha1.CompositionTest{
        metadata.name = "test-import-organization-exactly-as-stated"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "acme"
                spec = {
                    managementPolicies = ["Observe"]
                    providerConfigRef = {name = "aws-management", kind = "ProviderConfig"}
                    organization = {
                        externalName = "o-abc123def4"
                        managementPolicies = ["Observe"]
                        featureSet = "ALL"
                        enabledPolicyTypes = ["SERVICE_CONTROL_POLICY"]
                        awsServiceAccessPrincipals = ["ipam.amazonaws.com", "sso.amazonaws.com"]
                    }
                    organizationalUnits = [
                        {path = "Security", externalName = "ou-ab12-security", forProvider.tags = {}}
                        {path = "Workloads", externalName = "ou-ab12-workloads", forProvider.tags = {Owner = "Team: Payments"}}
                        {path = "Workloads/Prod-EU", externalName = "ou-ab12-prodeu", forProvider = {name = "Prod EU", tags = {}}}
                    ]
                    accounts = [
                        {
                            name = "audit"
                            email = "aws+audit@test.com"
                            ou = "Security"
                            externalName = "222222222222"
                            forProvider = {name = "Audit", tags = {}}
                        }
                        {
                            name = "prod"
                            email = "aws+prod@test.com"
                            ou = "Workloads/Prod-EU"
                            externalName = "333333333333"
                            forProvider = {name = "Acme Prod", tags = {Environment = "prod"}}
                        }
                        {
                            name = "legacy"
                            email = "aws+legacy@test.com"
                            externalName = "444444444444"
                            forProvider = {name = "Legacy Billing (2019)", tags = {}}
                        }
                    ]
                    delegatedAdministrators = [
                        {servicePrincipal = "ipam.amazonaws.com", account = "audit"}
                        {servicePrincipal = "guardduty.amazonaws.com", accountId = "555555555555"}
                    ]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "acme"
                    spec = {
                        managementPolicies = ["Observe"]
                        externalName = "o-abc123def4"
                        providerConfigRef = {name = "aws-management", kind = "ProviderConfig"}
                        organization = {
                            managementPolicies = ["Observe"]
                            featureSet = "ALL"
                            enabledPolicyTypes = ["SERVICE_CONTROL_POLICY"]
                            awsServiceAccessPrincipals = ["ipam.amazonaws.com", "sso.amazonaws.com"]
                            "(length(keys(@)))" = 4
                        }
                        organizationalUnits = [
                            {
                                path = "Security"
                                externalName = "ou-ab12-security"
                                forProvider = {"(length(keys(tags)))" = 0, "(length(keys(@)))" = 1}
                                accounts = [{
                                    name = "audit"
                                    email = "aws+audit@test.com"
                                    externalName = "222222222222"
                                    forProvider = {name = "Audit", "(length(keys(tags)))" = 0, "(length(keys(@)))" = 2}
                                    "(length(keys(@)))" = 4
                                }]
                                "(length(keys(@)))" = 4
                            }
                            {
                                path = "Workloads"
                                externalName = "ou-ab12-workloads"
                                forProvider = {tags = {Owner = "Team: Payments"}, "(length(keys(tags)))" = 1, "(length(keys(@)))" = 1}
                                "(length(keys(@)))" = 3
                            }
                            {
                                path = "Workloads/Prod-EU"
                                externalName = "ou-ab12-prodeu"
                                forProvider = {name = "Prod EU", "(length(keys(tags)))" = 0, "(length(keys(@)))" = 2}
                                accounts = [{
                                    name = "prod"
                                    email = "aws+prod@test.com"
                                    externalName = "333333333333"
                                    forProvider = {name = "Acme Prod", tags = {Environment = "prod"}, "(length(keys(tags)))" = 1, "(length(keys(@)))" = 2}
                                    "(length(keys(@)))" = 4
                                }]
                                "(length(keys(@)))" = 4
                            }
                        ]
                        accounts = [{
                            name = "legacy"
                            email = "aws+legacy@test.com"
                            externalName = "444444444444"
                            forProvider = {name = "Legacy Billing (2019)", "(length(keys(tags)))" = 0, "(length(keys(@)))" = 2}
                            "(length(keys(@)))" = 4
                        }]
                        delegatedAdministrators = [
                            {servicePrincipal = "ipam.amazonaws.com", accountRef.name = "audit", "(length(keys(@)))" = 2}
                            {servicePrincipal = "guardduty.amazonaws.com", accountId = "555555555555", "(length(keys(@)))" = 2}
                        ]
                    }
                }
            ]
        }
    }

    # =========================================================================
    # Networks: everything an exact import states reaches the Network
    # =========================================================================
    # ipam.ipv4 is the one block the Foundation writes in its own shape (poolRef
    # or poolId; the Network gets enabled: true). Every other block is the entry's.
    metav1alpha1.CompositionTest{
        metadata.name = "test-network-entry-reaches-the-network-as-stated"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "acme"
                spec = {
                    managementPolicies = ["Observe"]
                    providerConfigRef = {name = "aws-management", kind = "ProviderConfig"}
                    networks = [_network_entry]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "acme-prod"
                    spec = {
                        # managementPolicies, providerConfigRef, region, labels, tags and
                        # the ten blocks below
                        "(length(keys(@)))" = 15
                        managementPolicies = ["Observe"]
                        providerConfigRef = {name = "aws-management", kind = "ProviderConfig"}
                        region = "us-east-2"
                        tags = {Team = "payments"}
                        ipam = {
                            "(length(keys(@)))" = 3
                            ipv4 = {enabled = True, poolId = "ipam-pool-0aaa111bbb222ccc3", netmaskLength = 16}
                            ipv6Gua = _same(_network_entry.ipam.ipv6Gua)
                            resourcePlanning = _same(_network_entry.ipam.resourcePlanning) | {
                                ipv4 = _same(_network_entry.ipam.resourcePlanning.ipv4)
                                ipv6 = _same(_network_entry.ipam.resourcePlanning.ipv6)
                            }
                        }
                        vpc = _same(_network_entry.vpc)
                        subnetLayout = _same(_network_entry.subnetLayout)
                        subnets = [_same(_network_entry.subnets[0]), _same(_network_entry.subnets[1])]
                        internetGateway = _same(_network_entry.internetGateway)
                        egressOnlyInternetGateway = _same(_network_entry.egressOnlyInternetGateway)
                        nat = _same(_network_entry.nat)
                        routeTables = _same(_network_entry.routeTables)
                        transitGateway = _same(_network_entry.transitGateway)
                        flowLogs = _same(_network_entry.flowLogs)
                    }
                }
            ]
        }
    }

    # What a network states is kept over networkDefaults and spec.tags, also when
    # it is false, "" or {}; what it does not state comes from the defaults.
    metav1alpha1.CompositionTest{
        metadata.name = "test-network-keeps-false-and-empty-over-defaults"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "defaults"
                spec = {
                    tags = {Owner = "ops", Stage = "shared"}
                    networkDefaults = {
                        subnetLayout = {
                            availabilityZones = ["a", "b", "c"]
                            public = {enabled = True, netmaskLength = 24}
                            private = {enabled = True, netmaskLength = 20}
                        }
                        nat = {enabled = True, strategy = "SingleAz"}
                        flowLogs = {enabled = True, config = {destination = "s3", logDestinationArn = "arn:aws:s3:::logs"}}
                        tags = {Team = "platform", Stage = "default"}
                    }
                    networks = [{
                        name = "quiet"
                        region = "us-east-1"
                        vpc = {cidr = "10.0.0.0/16"}
                        subnetLayout = {public = {enabled = False}}
                        nat = {enabled = False}
                        flowLogs = {enabled = False, config = {}}
                        tags = {Stage = ""}
                    }]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "defaults-quiet"
                    spec = {
                        subnetLayout = {
                            availabilityZones = ["a", "b", "c"]
                            public = {enabled = False, netmaskLength = 24}
                            private = {enabled = True, netmaskLength = 20}
                        }
                        nat = {enabled = False, strategy = "SingleAz", "(length(keys(@)))" = 2}
                        flowLogs = {
                            enabled = False
                            "(length(keys(config)))" = 0
                            "(length(keys(@)))" = 2
                        }
                        tags = {Stage = "", Team = "platform", Owner = "ops"}
                    }
                }
            ]
        }
    }

    # =========================================================================
    # Networks: the shapes a subnet layout cannot describe
    # =========================================================================
    # Each block on its own, in a network that states nothing else: the Network
    # carries that block unchanged and no other.
    metav1alpha1.CompositionTest{
        metadata.name = "test-network-passes-on-each-shape-alone"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "alone"
                spec = {
                    networks = [{name = field.lower(), region = "us-east-2", "${field}" = block} for field, block in _shapes]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "alone-" + field.lower()
                    spec = {
                        # managementPolicies, providerConfigRef, region, labels, tags and the block
                        "(length(keys(@)))" = 6
                    } | _exactly(field, block)
                }
                for field, block in _shapes
            ]
        }
    }

    # All of them in one network. networkDefaults completes flowLogs as before and
    # adds nothing to the lists, which are the network's alone.
    metav1alpha1.CompositionTest{
        metadata.name = "test-network-passes-on-all-shapes-together"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "acme"
                spec = {
                    managementPolicies = ["Observe"]
                    networkDefaults.flowLogs = {enabled = True, config = {destination = "s3", logDestinationArn = "arn:aws:s3:::logs"}}
                    networks = [
                        {name = "shapes", region = "us-east-2"} | _shapes
                        {name = "plain", region = "us-east-2", vpc = {cidr = "10.61.0.0/16"}}
                    ]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "acme-shapes"
                    spec = {
                        # managementPolicies, providerConfigRef, region, labels, tags,
                        # flowLogs and the six blocks
                        "(length(keys(@)))" = 12
                        managementPolicies = ["Observe"]
                        flowLogs = {enabled = True, config = {destination = "s3", logDestinationArn = "arn:aws:s3:::logs"}}
                        **_exactly("vpc", _shapes.vpc)
                        **_exactly("subnets", _shapes.subnets)
                        **_exactly("routeTables", _shapes.routeTables)
                        **_exactly("transitGateway", _shapes.transitGateway)
                        **_exactly("additionalFlowLogs", _shapes.additionalFlowLogs)
                        **_exactly("vpcEndpoints", _shapes.vpcEndpoints)
                    }
                }
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "acme-plain"
                    # managementPolicies, providerConfigRef, region, labels, tags, vpc and flowLogs
                    spec = {"(length(keys(@)))" = 7}
                }
            ]
        }
    }

    # An IPv6-only subnet (ipv6.native: a /64 and no cidr) next to a dual-stack and an
    # IPv4 one: the Network carries native, and no cidr for that subnet.
    metav1alpha1.CompositionTest{
        metadata.name = "test-network-passes-on-an-ipv6-only-subnet"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "acme"
                spec = {
                    managementPolicies = ["Observe"]
                    networks = [{name = "v6", region = "us-east-2", vpc = {cidr = "10.70.0.0/16"}, subnets = _ipv6_only_subnets}]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "acme-v6"
                    spec = {
                        "(subnets[?ipv6.native].name)" = ["v6-pods-a"]
                        "(subnets[?!cidr].name)" = ["v6-pods-a"]
                        **_exactly("subnets", _ipv6_only_subnets)
                    }
                }
            ]
        }
    }

    # A network's labels are its own over spec.labels, like its tags; a network
    # without any has the Foundation's.
    metav1alpha1.CompositionTest{
        metadata.name = "test-network-labels-over-foundation-labels"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "labels"
                spec = {
                    labels = {team = "ops", stage = "shared"}
                    networks = [
                        {name = "own", region = "us-east-1", vpc = {cidr = "10.0.0.0/16"}, labels = {stage = "", tier = "1"}}
                        {name = "none", region = "us-east-1", vpc = {cidr = "10.1.0.0/16"}}
                    ]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "labels-own"
                    spec = _exactly("labels", {
                        "hops.ops.com.ai/foundation" = "labels"
                        "hops.ops.com.ai/managed" = "true"
                        team = "ops"
                        stage = ""
                        tier = "1"
                    })
                }
                {
                    apiVersion = _child
                    kind = "Network"
                    metadata.name = "labels-none"
                    spec = _exactly("labels", {
                        "hops.ops.com.ai/foundation" = "labels"
                        "hops.ops.com.ai/managed" = "true"
                        team = "ops"
                        stage = "shared"
                    })
                }
            ]
        }
    }

    # =========================================================================
    # An organization that holds only its management account
    # =========================================================================
    # No OUs, accounts or delegated administrators: organization.externalName
    # alone renders the Organization, so it can be adopted.
    metav1alpha1.CompositionTest{
        metadata.name = "test-import-organization-with-only-its-management-account"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "solo"
                spec = {
                    managementPolicies = ["Observe"]
                    organization = {
                        externalName = "o-abc123def4"
                        managementPolicies = ["Observe"]
                        featureSet = "ALL"
                        enabledPolicyTypes = []
                    }
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "solo"
                    spec = {
                        externalName = "o-abc123def4"
                        managementPolicies = ["Observe"]
                        organization = {
                            managementPolicies = ["Observe"]
                            featureSet = "ALL"
                            enabledPolicyTypes = []
                            "(length(keys(@)))" = 3
                        }
                        "(contains(keys(@), 'organizationalUnits'))" = False
                        "(contains(keys(@), 'accounts'))" = False
                    }
                }
            ]
        }
    }

    # =========================================================================
    # The role a member account ProviderConfig assumes
    # =========================================================================
    # memberAccountsProviderConfigs.roleName for all accounts, accounts[].roleName
    # for one. (The default, OrganizationAccountAccessRole, is pinned above.)
    # The credentials stay {source: PodIdentity} unless stated, and the Objects keep
    # their own managementPolicies (["*"]) in an Observe-only Foundation: they write
    # into the control plane, not into AWS.
    metav1alpha1.CompositionTest{
        metadata.name = "test-member-account-role-name"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "roles"
                spec = {
                    managementPolicies = ["Observe"]
                    memberAccountsProviderConfigs = {roleName = "HopsReadOnly"}
                    accounts = [
                        {name = "prod", email = "prod@test.com", externalName = "333333333333"}
                        {name = "legacy", email = "legacy@test.com", externalName = "444444444444", roleName = "platform/LegacyAdmin"}
                    ]
                }
            }
            observedResources = [
                _organization("roles", [
                    {name = "prod", id = "333333333333", ready = True}
                    {name = "legacy", id = "444444444444", ready = True}
                ], {})
            ]
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "roles-pc-prod"
                    spec.managementPolicies = ["*"]
                    spec.forProvider.manifest.spec = {
                        assumeRoleChain = [
                            {roleARN = "arn:aws:iam::333333333333:role/HopsReadOnly", "(length(keys(@)))" = 1}
                        ]
                        credentials = {source = "PodIdentity", "(length(keys(@)))" = 1}
                        "(length(keys(@)))" = 2
                    }
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "roles-pc-legacy"
                    spec.forProvider.manifest.spec.assumeRoleChain = [
                        {roleARN = "arn:aws:iam::444444444444:role/platform/LegacyAdmin", "(length(keys(@)))" = 1}
                    ]
                }
                # roleName is the Foundation's own: it is not passed to the Organization
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "roles"
                    spec.accounts = [
                        {name = "prod", email = "prod@test.com", externalName = "333333333333", "(length(keys(@)))" = 3}
                        {name = "legacy", email = "legacy@test.com", externalName = "444444444444", "(length(keys(@)))" = 3}
                    ]
                }
            ]
        }
    }

    # memberAccountsProviderConfigs.credentials is the ProviderConfig's
    # spec.credentials as given: a control plane that is not on EKS states its own.
    metav1alpha1.CompositionTest{
        metadata.name = "test-member-account-credentials"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "creds"
                spec = {
                    managementPolicies = ["Observe"]
                    memberAccountsProviderConfigs = {
                        credentials = {
                            source = "Secret"
                            secretRef = {namespace = "crossplane-system", name = "aws-creds", key = "credentials"}
                        }
                    }
                    accounts = [
                        {name = "prod", email = "prod@test.com", externalName = "333333333333"}
                    ]
                }
            }
            observedResources = [
                _organization("creds", [
                    {name = "prod", id = "333333333333", ready = True}
                ], {})
            ]
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "creds-pc-prod"
                    spec.forProvider.manifest.spec = {
                        assumeRoleChain = [
                            {roleARN = "arn:aws:iam::333333333333:role/OrganizationAccountAccessRole"}
                        ]
                        credentials = {
                            source = "Secret"
                            secretRef = {namespace = "crossplane-system", name = "aws-creds", key = "credentials"}
                            "(length(keys(@)))" = 2
                        }
                        "(length(keys(@)))" = 2
                    }
                }
            ]
        }
    }

    # =========================================================================
    # Policies and their attachments reach the Organization as stated
    # =========================================================================
    metav1alpha1.CompositionTest{
        metadata.name = "test-import-policies"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "policies"
                spec = {
                    managementPolicies = ["Observe"]
                    organization = {externalName = "o-abc123def4", managementPolicies = ["Observe"]}
                    policies = _policies
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "Organization"
                    metadata.name = "policies"
                    spec.policies = [
                        _same(_policies[0]) | {
                            forProvider = _same(_policies[0].forProvider) | {"(length(keys(tags)))" = 0}
                            attachments = _same(_policies[0].attachments)
                        }
                        _same(_policies[1]) | {forProvider = _same(_policies[1].forProvider)}
                    ]
                }
            ]
        }
    }

    # =========================================================================
    # Shares with IAM identities and services
    # =========================================================================
    # An IAM role or user is stated by arn, a service by id; the RAMShare gets
    # each in the field its type reads. As for every other principal, one that
    # lacks its value holds its share back: resourceRefs lists every composed
    # resource and lists are compared exactly.

    metav1alpha1.CompositionTest{
        metadata.name = "test-import-shares-with-iam-identities-and-services"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "principals"
                spec = {
                    managementPolicies = ["Observe"]
                    region = "us-east-1"
                    ramShares = [
                        {
                            name = "ca"
                            principals = [
                                {name = "issuer", type = "iamRole", arn = "arn:aws:iam::333333333333:role/pki/cert-issuer"}
                                {name = "alice", type = "iamUser", arn = "arn:aws:iam::333333333333:user/alice@example.com"}
                                {name = "connector", type = "service", id = "pca-connector-ad.amazonaws.com"}
                            ]
                        }
                        {name = "role-without-arn", principals = [{name = "issuer", type = "iamRole"}]}
                        {name = "user-without-arn", principals = [{name = "alice", type = "iamUser"}]}
                        {name = "service-without-id", principals = [{name = "connector", type = "service"}]}
                    ]
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "RAMShare"
                    metadata.name = "principals-ca"
                    spec.principals = [
                        {name = "issuer", type = "iamRole", arn = "arn:aws:iam::333333333333:role/pki/cert-issuer"}
                        {name = "alice", type = "iamUser", arn = "arn:aws:iam::333333333333:user/alice@example.com"}
                        {name = "connector", type = "service", id = "pca-connector-ad.amazonaws.com"}
                    ]
                }
                {
                    apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                    kind = "Foundation"
                    metadata.name = "principals"
                    spec.crossplane.resourceRefs = [
                        {apiVersion = _child, kind = "RAMShare", name = "principals-ca"}
                    ]
                }
            ]
        }
    }

    # =========================================================================
    # Pools with several CIDRs, and with none
    # =========================================================================
    # The Foundation passes pools on as given, so what the IPAM package has for
    # them arrives there: additionalCidrs, and an explicit provisionCidr = false.

    metav1alpha1.CompositionTest{
        metadata.name = "test-import-pool-cidrs-reach-the-ipam"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "cidrs"
                spec = {
                    managementPolicies = ["Observe"]
                    region = "us-east-1"
                    ipam.pools = _pools_with_and_without_cidrs
                }
            }
            assertResources = [
                {
                    apiVersion = _child
                    kind = "IPAM"
                    metadata.name = "cidrs-ipam"
                    spec.pools = _pools_with_and_without_cidrs
                }
            ]
        }
    }
]

items = _items
