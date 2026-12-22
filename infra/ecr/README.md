# Captcha Demo image registry

This root owns `app47/captcha-demo` in `us-east-1` using its own state key,
`ecs/captcha-demo/ecr.tfstate`. Staging and production use the same repository.
Their deployment roles continue to handle images. The ECR management role has
its own AWS access and state lock.

## Adopt the existing repository

1. Check the inventory and state of the current account infrastructure and
   both ECS roots for an existing owner of the repository and its policies.
   If another root owns them, coordinate the state handoff before importing.
2. Confirm the adoption baseline still matches the repository. It uses AES256
   encryption, scan on push, and a policy that expires untagged images after
   14 days. It has no resource tags or repository access policy. The workflow
   reads the existing image tag mutability and preserves it during import.
   Account-wide scanning and replication are managed separately.
3. Set `CAPTCHA_DEMO_ECR_ROLE_ARN` to the central IAM/OIDC role for this root.
   Its trust must be scoped to this repository's `main` branch. Scope access
   to the ECR repository and the state object and lock. Use the usual
   central IAM workflow for role changes. The ECR role needs no image
   deletion permission.
4. Run **Manage captcha-demo ECR** from `main` in `adopt` mode to preview.
   Expect import-only changes and no creation, update, replacement, or
   deletion. Resolve any discrepancy before running again with apply checked.
   Verify the next adoption plan has no changes.
5. Confirm staging can push and deploy a candidate from the same URI. The
   production service keeps its current image until the next release. Review
   immutable image tags and the [standard tags](../../docs/AWS_TAGGING.md) in
   a separate `manage` plan.

## Bootstrap and ongoing management

Use `manage` with the reviewed settings to plan and apply repository updates.
The workflow enables and verifies immutable image tags. Confirm legacy
`latest` writers have stopped before applying. For a fresh environment,
create the ECR repository first, build and push an image, and then deploy
ECS. If the repository needs to be recreated, repeat that order and restore
any retained images needed for rollback. Terraform protects the repository
from destruction and leaves image-layer retention to the separately reviewed
lifecycle policy.

## Image retirement

After adoption, preview any current ECR lifecycle rules and start with a
scheduled report of ordinary candidates older than 30 days, by digest, region,
and reason. Exclude images used by running or pending workloads, in-flight
promotions, explicit holds, and at least the last five distinct successful
production releases. Include any manifests needed by those images. Skip
selection if any workload, digest, or release record cannot be verified.
Deletion needs a separate review, a shared deployment lock, and a final
protection check before any image is deleted by digest.
