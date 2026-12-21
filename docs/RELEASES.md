# Releasing Captcha Demo

`VERSION` is a single `YY.MAJOR.MINOR.PATCH` line packaged in the image and
shown on the welcome page. The initial release is `26.1.0.0`. Bump the minor
component for features and reset the patch to zero. Bump the patch for fixes,
dependencies, and docs. Reserve major increments for significant changes.

1. Bring the branch up to date with `main`, set `VERSION`, and add the
   [release note](RELEASE_NOTES.md). Push the final candidate to a `feature/*`
   or `hotfix/*` branch. The staging workflow can also be dispatched there.
2. Staging runs Rails tests, builds a candidate tagged by commit and Actions
   attempt, deploys its digest, and checks the ECS rollout and health URL. It
   records the version, source commit and tree, digest, and timestamps in
   GitHub Deployments, then publishes the ECR version tag. Retry a failed
   publishing job to resume publication of the same digest.
3. Confirm the version on staging's welcome page. Complete a challenge and
   submit the form at `https://captcha-demo.app47.net/demo`. Confirm the success
   page and the running task's Ruby version in the Puma startup logs.
4. Merge the reviewed PR once the staging workflow succeeds. A push to `main`
   promotes the staged digest only if the version changed and the source tree,
   staging workflow result, and ECR version tag agree. A merge or squash SHA
   may differ from staging when the entire source tree is identical. If the
   source changes after publication, stage a new version before merging.
5. Production verifies the rollout and records the successful deployment in
   GitHub Deployments. Dispatch the production workflow on `main` to retry the
   version currently on that branch.

Staging and production share one ECR repository. An ECR version tag belongs to
one release. Staging checks for collisions and production rechecks the tag
against the recorded digest. Registry-enforced immutability and image
retirement are tracked separately from [ECR adoption](../infra/ecr/README.md).

Customer workloads run independently of this demo, so both environments use
Fargate Spot and can tolerate brief outages when Spot capacity is interrupted
or unavailable. Deployments set the desired count to one task, so a deploy
starts the demo if its ECS service was scaled to zero.
