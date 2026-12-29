import models.io.upbound.dev.meta.v1alpha1 as metav1alpha1

# =============================================================================
# Unit Tests: Foundation -> IdentityCenter pass-through
# =============================================================================
# Foundation passes identityCenter.groups, users and permissionSets to the
# IdentityCenter XR as given. These tests pin what an import (hops scan) relies on:
# every field arrives, strings stay strings, and only account names are rewritten.
# Keys in parentheses are JMESPath expressions (they can assert a field is absent).

_composition = "apis/foundations/composition.yaml"
_xrd = "apis/foundations/definition.yaml"

_items = [
    # =========================================================================
    # Assignments that are not a full grid, and a principal referenced by ID
    # =========================================================================
    # accountId may be an account name: one the Organization has resolved becomes
    # its ID, an account ID is passed on as given.

    metav1alpha1.CompositionTest{
        metadata.name = "test-assignments-list-passed-through"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = True
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "assign"
                spec = {
                    managementPolicies = ["Observe"]
                    region = "us-east-1"
                    organizationalUnits = [{path = "Teams"}]
                    accounts = [{name = "team-alpha", email = "alpha@test.com", ou = "Teams"}]
                    identityCenter = {
                        identityStoreId = "d-test123"
                        instanceArn = "arn:aws:sso:::instance/ssoins-test"
                        groups = [{name = "Admins"}, {name = "Auditors"}]
                        permissionSets = [{
                            name = "Mixed"
                            assignmentManagementPolicies = ["Observe"]
                            assignments = [
                                # Admins in alpha only, Auditors in another account only: not a grid
                                {accountId = "team-alpha", principal = {type = "GROUP", name = "Admins"}},
                                {accountId = "999999999999", principal = {type = "GROUP", name = "Auditors"}},
                                # A group synced from an external identity provider, by ID
                                {accountId = "team-alpha", principal = {type = "GROUP", id = "44b8f4e8-20a1-7095-6b7c-8d9e0f1a2b3c"}}
                            ]
                        }]
                    }
                }
            }
            observedResources = [
                {
                    apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                    kind = "Organization"
                    metadata = {
                        name = "assign"
                        annotations = {
                            "crossplane.io/composition-resource-name" = "organization"
                        }
                    }
                    status = {
                        conditions = [{type = "Ready", status = "True"}]
                        accounts = [{name = "team-alpha", id = "123456789012", ready = True}]
                    }
                }
            ]
            assertResources = [
                {
                    apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                    kind = "IdentityCenter"
                    metadata.name = "assign-identity-center"
                    spec.managementPolicies = ["Observe"]
                    spec.permissionSets = [{
                        name = "Mixed"
                        assignmentManagementPolicies = ["Observe"]
                        assignments = [
                            {accountId = "123456789012", principal = {type = "GROUP", name = "Admins"}},
                            {accountId = "999999999999", principal = {type = "GROUP", name = "Auditors"}},
                            {accountId = "123456789012", principal = {type = "GROUP", id = "44b8f4e8-20a1-7095-6b7c-8d9e0f1a2b3c"}}
                        ]
                        "(contains(keys(@), 'assignToAccounts'))" = False
                    }]
                }
            ]
        }
    },

    # =========================================================================
    # Import: exact live tags, no description, relay state, forProvider
    # =========================================================================
    # description "" and forProvider.tags {} must arrive as given: IdentityCenter
    # reads them as "no description" and "no tags". Omitted fields stay omitted.

    metav1alpha1.CompositionTest{
        metadata.name = "test-import-fields-passed-through"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = True
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "import"
                spec = {
                    managementPolicies = ["Observe"]
                    region = "us-east-1"
                    identityCenter = {
                        identityStoreId = "d-test123"
                        instanceArn = "arn:aws:sso:::instance/ssoins-test"
                        relayState = "https://example.com/start"
                        groups = [{
                            name = "admins"
                            externalName = "94482488-3041-7026-18f3-be45837cd0e4"
                            forProvider = {description = "Created by Okta"}
                        }]
                        users = [{
                            username = "jane"
                            email = "jane@example.com"
                            displayName = ""
                            firstName = ""
                            externalName = "84a8c4c8-9071-70d5-2c4e-9b0f3a1d5e77"
                            forProvider = {emails = {value = "jane@example.com"}}
                        }]
                        permissionSets = [
                            {
                                name = "Exact"
                                description = ""
                                relayState = "https://console.aws.amazon.com/billing/home"
                                externalName = "arn:aws:sso:::permissionSet/ssoins-test/ps-1,arn:aws:sso:::instance/ssoins-test"
                                forProvider = {tags = {CostCenter = "1234"}}
                            },
                            {
                                name = "Untagged"
                                description = ""
                                forProvider = {tags = {}}
                            },
                            {
                                name = "Merged"
                                tags = {Team = "platform"}
                            }
                        ]
                    }
                }
            }
            assertResources = [
                {
                    apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                    kind = "IdentityCenter"
                    metadata.name = "import-identity-center"
                    spec.identityCenter = {
                        instanceArn = "arn:aws:sso:::instance/ssoins-test"
                        relayState = "https://example.com/start"
                    }
                    spec.groups = [{
                        name = "admins"
                        externalName = "94482488-3041-7026-18f3-be45837cd0e4"
                        forProvider = {description = "Created by Okta"}
                    }]
                    spec.users = [{
                        username = "jane"
                        email = "jane@example.com"
                        displayName = ""
                        firstName = ""
                        externalName = "84a8c4c8-9071-70d5-2c4e-9b0f3a1d5e77"
                        forProvider = {emails = {value = "jane@example.com"}}
                        "(length(keys(forProvider.emails)))" = 1
                    }]
                    spec.permissionSets = [
                        {
                            name = "Exact"
                            description = ""
                            relayState = "https://console.aws.amazon.com/billing/home"
                            externalName = "arn:aws:sso:::permissionSet/ssoins-test/ps-1,arn:aws:sso:::instance/ssoins-test"
                            forProvider = {tags = {CostCenter = "1234"}}
                            "(length(keys(forProvider.tags)))" = 1
                            "(contains(keys(@), 'tags'))" = False
                        },
                        {
                            name = "Untagged"
                            description = ""
                            "(length(keys(forProvider.tags)))" = 0
                        },
                        {
                            name = "Merged"
                            tags = {Team = "platform"}
                            "(contains(keys(@), 'description'))" = False
                            "(contains(keys(@), 'forProvider'))" = False
                        }
                    ]
                }
            ]
        }
    },

    # =========================================================================
    # Strings that look like YAML syntax or other types stay the strings given
    # =========================================================================

    metav1alpha1.CompositionTest{
        metadata.name = "test-strings-with-yaml-syntax-stay-strings"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = True
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "strings"
                spec = {
                    managementPolicies = ["*"]
                    region = "us-east-1"
                    providerConfigRef = {name = "123456789012"}
                    identityCenter = {
                        identityStoreId = "d-test123"
                        instanceArn = "arn:aws:sso:::instance/ssoins-test"
                        groups = [
                            {name = "ops", displayName = "Ops: On-Call", description = "Yes"},
                            {name = "on", displayName = "On"}
                        ]
                        users = [{
                            username = "null"
                            email = "jane@example.com"
                            displayName = "Doe, Jane: SRE #1"
                            firstName = "True"
                            lastName = "123"
                        }]
                        permissionSets = [{
                            name = "123"
                            description = "Break-glass: prod & staging <admins>"
                            inlinePolicy = '{"Version": "2012-10-17", "Statement": []}'
                            customerManagedPolicies = [{name = "on", path = "/1/"}]
                            assignToAccounts = ["012345678901"]
                            assignToGroups = ["ops"]
                        }]
                    }
                }
            }
            assertResources = [
                {
                    apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                    kind = "IdentityCenter"
                    metadata.name = "strings-identity-center"
                    spec.providerConfigRef = {name = "123456789012", kind = "ProviderConfig"}
                    spec.groups = [
                        {name = "ops", displayName = "Ops: On-Call", description = "Yes"},
                        {name = "on", displayName = "On"}
                    ]
                    spec.users = [{
                        username = "null"
                        email = "jane@example.com"
                        displayName = "Doe, Jane: SRE #1"
                        firstName = "True"
                        lastName = "123"
                    }]
                    spec.permissionSets = [{
                        name = "123"
                        description = "Break-glass: prod & staging <admins>"
                        # Exactly the string given: no leading or trailing newline added
                        inlinePolicy = '{"Version": "2012-10-17", "Statement": []}'
                        customerManagedPolicies = [{name = "on", path = "/1/"}]
                        assignToAccounts = ["012345678901"]
                        assignToGroups = ["ops"]
                    }]
                }
            ]
        }
    },

    # =========================================================================
    # Fields the released IdentityCenter XRD does not have yet
    # =========================================================================
    # permissionsBoundary and users without email need the aws-identity-center
    # release that adds them, so this test does not validate against the
    # released schema. Set validate = True once that release is a dependency.

    metav1alpha1.CompositionTest{
        metadata.name = "test-permissions-boundary-and-user-without-email-passed-through"
        spec = {
            compositionPath = _composition
            xrdPath = _xrd
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "Foundation"
                metadata.name = "boundary"
                spec = {
                    managementPolicies = ["Observe"]
                    region = "us-east-1"
                    identityCenter = {
                        identityStoreId = "d-test123"
                        instanceArn = "arn:aws:sso:::instance/ssoins-test"
                        users = [{username = "svc-deploy", displayName = "", firstName = ""}]
                        permissionSets = [{
                            name = "Bounded"
                            permissionsBoundary = {managedPolicyArn = "arn:aws:iam::aws:policy/PowerUserAccess"}
                        }]
                    }
                }
            }
            assertResources = [
                {
                    apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                    kind = "IdentityCenter"
                    metadata.name = "boundary-identity-center"
                    spec.users = [{
                        username = "svc-deploy"
                        displayName = ""
                        firstName = ""
                        "(contains(keys(@), 'email'))" = False
                    }]
                    spec.permissionSets = [{
                        name = "Bounded"
                        permissionsBoundary = {managedPolicyArn = "arn:aws:iam::aws:policy/PowerUserAccess"}
                    }]
                }
            ]
        }
    }
]

items = _items
