terraform {
  required_version = "~> 1.14"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.10.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

locals {
  name = "app47/captcha-demo"
  standard_tags = {
    Name        = local.name
    Project     = "captcha-demo"
    Environment = "production"
    ManagedBy   = "terraform"
    Repository  = "App47/captcha-demo"
  }
}

resource "aws_ecr_repository" "captcha_demo" {
  name                 = local.name
  force_delete         = false
  image_tag_mutability = "IMMUTABLE"
  tags                 = var.adopt_existing ? {} : local.standard_tags

  encryption_configuration {
    encryption_type = "AES256"
  }

  image_scanning_configuration {
    scan_on_push = true
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_ecr_lifecycle_policy" "captcha_demo" {
  repository = aws_ecr_repository.captcha_demo.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Expire untagged"
      selection = {
        tagStatus   = "untagged"
        countType   = "sinceImagePushed"
        countUnit   = "days"
        countNumber = 14
      }
      action = { type = "expire" }
    }]
  })
}

import {
  for_each = var.adopt_existing ? toset([local.name]) : toset([])
  to       = aws_ecr_repository.captcha_demo
  id       = each.value
}

import {
  for_each = var.adopt_existing ? toset([local.name]) : toset([])
  to       = aws_ecr_lifecycle_policy.captcha_demo
  id       = each.value
}
