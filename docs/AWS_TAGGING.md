# AWS tagging

This repository follows the [App47 AWS tagging guide][app47-tagging] with the
compatibility exceptions below. The application has no tenant.

| Key | Captcha Demo value |
| --- | --- |
| `Name` | A resource name, log path, certificate hostname, or rule label. |
| `Project` | `captcha-demo` |
| `Environment` | `staging` or `production` |
| `ManagedBy` | `Terraform` on ECS stacks and `terraform` on ECR |
| `Repository` | `App47/captcha-demo` |
| `Tenant` | Omitted under the App47 rule for tenant-free resources. |

The ECS roots use AWS provider defaults for common tags. Preserve the existing
`Role` tags and the current `ManagedBy` value while checking reporting consumers.
The shared ECR repository uses `Environment=production`. `App47/aws-config`
uses `prod` for its own production resource tags. The Captcha Demo deploy
roles authorize ACM and EC2 writes using the application stacks' existing
`Project` and `Environment` values, including `production`. Coordinate any
future normalization with the central IAM policies.

## Inventory

All regional resources are in `us-east-1`. IAM and Route 53 are global.

- `infra/staging` and `infra/production` manage an ECS cluster, service, and
  task definition, an ALB listener rule and target group, an ACM certificate,
  a CloudWatch log group, a security group, and the ECS roles and key policy.
- `infra/ecr` manages the shared image repository. Preserve live tags during
  adoption and add standard tags in a separate management plan.

ECS propagates service tags to newly launched tasks. Route 53 records, ACM
validation waiters, listener certificate attachments, IAM policy attachments,
inline security group rules, and ECR repository and lifecycle policies have no
independent tags in these Terraform configurations. The shared ALB, listener,
VPC, subnets, hosted zones, state bucket, SSM parameters, and deployment roles
are managed outside these roots.

## Review and verification

Review tagging separately from task sizing, image releases, and ECR adoption.
For a tag-only ECS plan, use the deployed image and task sizing as the baseline.
Expect in-place tag updates on existing resources. Preserve physical names,
unrelated legacy tags and any established Name that differs from the proposed
label until consumers have been checked.

After applying through GitHub Actions, sample the tags on each resource type
and on a newly launched ECS task. Verify the expected values in New Relic's AWS
integration and in AWS cost reporting for the tag keys that are activated.
Coordinate any billing key or dashboard migration with the account owners.

[app47-tagging]: https://github.com/App47/aws-config/blob/main/docs/AWS_TAGGING.md
