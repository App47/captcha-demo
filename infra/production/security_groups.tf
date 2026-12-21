resource "aws_security_group" "ecs_service" {
  name        = local.svc_sg_name
  description = "Allow inbound from ALB only"
  vpc_id      = var.vpc_id

  tags = {
    Name = local.svc_sg_name
    Role = "ecs-sg"
  }

  ingress {
    from_port       = var.container_port
    to_port         = var.container_port
    protocol        = "tcp"
    security_groups = [var.alb_security_group_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}
