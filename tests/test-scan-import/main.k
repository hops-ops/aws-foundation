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
# IdentityCenter assignments, IPAM scopes[].forProvider, RAMShare
# externalName/forProvider). Set it to True once those are dependencies.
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

_items = [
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
]

items = _items
