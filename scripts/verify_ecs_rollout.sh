#!/usr/bin/env bash
set -euo pipefail

cluster=$(terraform output -raw cluster_name)
service=$(terraform output -raw service_name)
task_definition=$(terraform output -raw task_definition_arn)

aws ecs wait services-stable --cluster "$cluster" --services "$service"
aws ecs describe-services --cluster "$cluster" --services "$service" |
  jq -e --arg task "$task_definition" '
    .failures == [] and (.services | length) == 1 and
    (.services[0] |
      .taskDefinition == $task and .desiredCount > 0 and .runningCount == .desiredCount and
      (.deployments | length) == 1 and .deployments[0].rolloutState == "COMPLETED")
  '
aws ecs describe-task-definition --task-definition "$task_definition" |
  jq -e --arg image "$TF_VAR_image_url" '
    any(.taskDefinition.containerDefinitions[]; .name == "captcha-demo" and .image == $image)
  '
