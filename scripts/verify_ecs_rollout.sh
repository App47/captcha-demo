#!/usr/bin/env bash
set -euo pipefail

cluster=$(terraform output -raw cluster_name)
service=$(terraform output -raw service_name)
task_definition=$(terraform output -raw task_definition_arn)

# ECS can reach the target task count before it marks the rollout complete.
for attempt in {1..40}; do
  deployment=$(aws ecs describe-services --cluster "$cluster" --services "$service" --output json)
  if jq -e --arg task "$task_definition" '
    (.failures // []) == [] and (.services | length) == 1 and
    (.services[0] |
      .taskDefinition == $task and .desiredCount > 0 and .runningCount == .desiredCount and
      (.deployments | length) == 1 and .deployments[0].rolloutState == "COMPLETED")
  ' <<< "$deployment" > /dev/null; then
    break
  fi

  if (( attempt == 40 )); then
    printf 'ECS service %s did not complete rollout of %s.\n' "$service" "${task_definition##*/}" >&2
    jq -c '{failures, services: [.services[]? | {
      taskDefinition, desiredCount, runningCount,
      deployments: [.deployments[]? | {status, taskDefinition, rolloutState, rolloutStateReason}]
    }]}' <<< "$deployment" >&2
    exit 1
  fi
  sleep 15
done

if ! aws ecs describe-task-definition --task-definition "$task_definition" --output json |
  jq -e --arg image "$TF_VAR_image_url" '
    any(.taskDefinition.containerDefinitions[]; .name == "captcha-demo" and .image == $image)
  ' > /dev/null; then
  printf 'Could not verify the expected image in task definition %s.\n' "${task_definition##*/}" >&2
  exit 1
fi
