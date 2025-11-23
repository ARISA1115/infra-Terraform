# コンピュートリソースの定義
# ECS（クラスター、タスク定義、サービス、Auto Scaling）と ALB を集約

# AWSアカウントIDを動的に取得（Secrets Manager ARN構築用）
data "aws_caller_identity" "ecs" {}

locals {
  account_id = data.aws_caller_identity.ecs.account_id
}

# ============================================================================
# ALB（アプリケーションロードバランサー）
# ============================================================================

# アプリケーションロードバランサー（ALB）の定義
resource "aws_lb" "main_alb" {
  name               = "${var.project_prefix}-main-alb"
  internal           = false                               # パブリック ALB として構成
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_sg.id]   # ALB に適用するセキュリティグループ
  subnets            = [
    aws_subnet.public1.id,
    aws_subnet.public2.id
  ]

  enable_deletion_protection = false                       # 削除保護を無効化

  tags = {
    Name = "${var.project_prefix}-main-alb"
  }
}

# ターゲットグループの定義（ALB がリクエストを転送する先）
resource "aws_lb_target_group" "main_target_group" {
  name        = "${var.project_prefix}-main-target-group"
  port        = 8000
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main.id
  target_type = "ip"                                       # Fargate の場合は 'ip' を指定

  # ヘルスチェックの設定
  health_check {
    interval            = 30
    path                = "/"
    protocol            = "HTTP"
    timeout             = 5
    healthy_threshold   = 3
    unhealthy_threshold = 3
  }

  # セッション維持設定（Cookie によるスティッキーセッション）
  stickiness {
    type            = "lb_cookie"
    enabled         = true
    cookie_duration = 86400
  }

  tags = {
    Name = "${var.project_prefix}-main-target-group"
  }
}

# HTTPS リスナーの定義（ALB が HTTPS リクエストを受け取り、ターゲットグループに転送）
resource "aws_lb_listener" "https_listener" {
  load_balancer_arn = aws_lb.main_alb.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-2016-08"
  certificate_arn   = var.acm_certificate_arn_ap_northeast_1              # ACM 証明書の ARN を指定

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.main_target_group.arn
  }
}

# HTTP リスナーの定義（ALB が HTTP リクエストを受け取り、ターゲットグループに転送）
resource "aws_lb_listener" "http_listener" {
  load_balancer_arn = aws_lb.main_alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.main_target_group.arn
  }
}

# ============================================================================
# ECS（Elastic Container Service）
# ============================================================================

# ECS クラスターの定義（Fargate でアプリケーションを実行）
resource "aws_ecs_cluster" "main" {
  name = "${var.project_prefix}-ecs-cluster"
}

# ECS タスク定義（Fargate: init-datadog → datadog-agent → DB Migration → FastAPI App）
resource "aws_ecs_task_definition" "main" {
  family                   = "${var.project_prefix}-saburo-app-task"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.ecs_task_execution_role.arn
  task_role_arn            = aws_iam_role.ecs_task_role.arn

  container_definitions = jsonencode([
    {
      name         = "init-datadog",
      image        = "datadog/cws-instrumentation:latest",
      essential    = false,
      command      = ["/cws-instrumentation", "setup", "--cws-volume-mount", "/cws-instrumentation-volume"],
      mountPoints  = [{
        sourceVolume  = "cws-instrumentation-volume",
        containerPath = "/cws-instrumentation-volume",
        readOnly      = false
      }],
      user         = "0",
      logConfiguration = {
        logDriver = "awslogs",
        options = {
          awslogs-group         = "/ecs/datadog",
          awslogs-region        = "ap-northeast-1",
          awslogs-stream-prefix = "cws-instrumentation-init"
        }
      }
    },
{
  name        = "datadog-agent",
  image       = "datadog/agent:latest",
  essential   = true,

  secrets = [
    { 
      name      = "DD_API_KEY", 
      valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/datadog-IQUsil:DD_API_KEY::" 
    }
  ],
  environment = [
    { name  = "DD_SITE", value = "ap1.datadoghq.com" },
    { name  = "ECS_FARGATE", value = "true" },
    { name  = "DD_CONTAINER_METRICS_ENABLED", value = "true" },
    { name  = "DD_LOGS_ENABLED", value = "true"},
    { name  = "DD_PROCESS_AGENT_ENABLED", value = "true"},
    { name  = "DD_PROCESS_CONFIG_ENABLED", value = "true"},
    { name  = "DD_LOGS_CONFIG_CONTAINER_COLLECT_ALL", value = "true"},
    { name  = "DD_APM_ENABLED", value = "true"},
    { name  = "DD_TRACE_ENABLED", value = "true"}
  ],
  logConfiguration = {
    logDriver = "awslogs",
    options = {
      awslogs-group         = "/ecs/datadog",
      awslogs-region        = "ap-northeast-1",
      awslogs-stream-prefix = "datadog-agent"
    }
  },
  healthCheck = {
    command     = ["CMD-SHELL", "/probe.sh"],
    interval    = 30,
    timeout     = 5,
    retries     = 2,
    startPeriod = 60
  }
},
  {
      name           = "db-migration",
      image          = "${var.ecr_image_uri}:latest",
      essential      = false,
      entryPoint     = ["/bin/sh", "-c"],
      command        = ["cd /app && alembic upgrade head"],
      secrets = [
        { 
          name = "MYSQL_ROOT_PASSWORD", 
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials-4w84iT:MYSQL_ROOT_PASSWORD::" 
        },
        { 
          name = "MYSQL_DATABASE", 
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials-4w84iT:MYSQL_DATABASE::" 
        },
        { 
          name = "MYSQL_USER",     
          valueFrom =  "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials-4w84iT:MYSQL_USER::"       
        },
        { 
          name = "MYSQL_PASSWORD", 
          valueFrom =  "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials-4w84iT:MYSQL_PASSWORD::" 
        },
        { 
          name = "DATABASE_URL",   
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials-4w84iT:DATABASE_URL::" 
        }
      ],
      dependsOn = [
        {
          containerName = "datadog-agent",
          condition     = "HEALTHY"
        }
      ],
      logConfiguration = {
        logDriver = "awslogs",
        options = {
          awslogs-group         = "/ecs/datadog",
          awslogs-region        = "ap-northeast-1",
          awslogs-stream-prefix = "db-migration"
        }
      }
    },
    {
      name  = "fastapi-app",
      image = "${var.ecr_image_uri}:latest",
      essential = true,
      secrets = [
        { 
          name = "MYSQL_DATABASE",       
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:MYSQL_DATABASE::" 
        },
        { 
          name = "MYSQL_USER",           
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:MYSQL_USER::" 
        },
        { 
          name = "MYSQL_PASSWORD",       
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:MYSQL_PASSWORD::" 
        },
        { 
          name = "MYSQL_ROOT_PASSWORD",  
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:MYSQL_ROOT_PASSWORD::" 
        },
        { 
          name = "DATABASE_URL",         
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:DATABASE_URL::" 
        },
        { 
          name = "ADMIN_PIN_CODE",       
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:ADMIN_PIN_CODE::" 
        },
        { 
          name = "SECRET_KEY",           
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:SECRET_KEY::" 
        },
        { name = "OPENAI_API_KEY",       
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:OPENAI_API_KEY::" 
        },
        { name = "OPENAI_MODEL",         
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:OPENAI_MODEL::" 
        },
        { name = "AWS_ACCESS_KEY_ID",         
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/datadog:AWS_ACCESS_KEY_ID::" 
        },
        { name = "AWS_SECRET_ACCESS_KEY",         
          valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/datadog:AWS_SECRET_ACCESS_KEY::" 
        }
      ],
      portMappings = [
        {
          containerPort = 8000,
          hostPort      = 8000,
          protocol      = "tcp"
        }
      ],
      command: [
        "uvicorn",
        "main:app",
        "--host", "0.0.0.0",
        "--port", "8000",
        "--log-level", "info"
      ],
      dependsOn = [
        {
          containerName = "datadog-agent",
          condition     = "HEALTHY"
        },
        {
          containerName = "init-datadog",
          condition     = "SUCCESS"
        },
        {
          containerName = "db-migration",
          condition     = "SUCCESS"
        }
      ],
      mountPoints = [{
        sourceVolume = "cws-instrumentation-volume",
        containerPath = "/cws-instrumentation-volume",
        readOnly = true
      }],
      linuxParameters = {
        capabilities = {
          add = ["SYS_PTRACE"]
        }
      },
      logConfiguration = {
        logDriver = "awslogs",
        options = {
          awslogs-group         = "/ecs/datadog",
          awslogs-region        = "ap-northeast-1",
          awslogs-stream-prefix = "fastapi-app"
        }
      }
    }
  ])

  volume {
    name = "cws-instrumentation-volume"
  }
}

# MySQL接続確認用のタスク定義（RunTask用）
resource "aws_ecs_task_definition" "mysql_client" {
  family                   = "${var.project_prefix}-mysql-client"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.ecs_task_execution_role.arn
  task_role_arn            = aws_iam_role.ecs_task_role.arn

  container_definitions = jsonencode([
    {
      name  = "mysql-client",
      image = "mysql:8.0",
      essential = true,
      entryPoint = ["/bin/sh", "-c"],
      command    = ["sleep 3600"],
      secrets = [
        { name = "MYSQL_DATABASE",       valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:MYSQL_DATABASE::" },
        { name = "MYSQL_USER",           valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:MYSQL_USER::" },
        { name = "MYSQL_PASSWORD",       valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:MYSQL_PASSWORD::" },
        { name = "MYSQL_ROOT_PASSWORD",  valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:MYSQL_ROOT_PASSWORD::" },
        { name = "DATABASE_URL",         valueFrom = "arn:aws:secretsmanager:ap-northeast-1:${local.account_id}:secret:prod/saburo-fastapi/db-credentials:DATABASE_URL::" }
      ],
      logConfiguration = {
        logDriver = "awslogs",
        options = {
          awslogs-group         = "/ecs/datadog",
          awslogs-region        = "ap-northeast-1",
          awslogs-stream-prefix = "mysql-client"
        }
      }
    }
  ])
}

# ECS サービスの定義（Fargate でアプリケーションを実行し、ALB に登録）
resource "aws_ecs_service" "main" {
  name            = "${var.project_prefix}-ecs-service"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.main.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  # ECS Exec を有効化
  enable_execute_command = true

  # サブネットとセキュリティグループの指定（プライベートサブネットで実行）
  network_configuration {
    subnets         = [aws_subnet.private1.id, aws_subnet.private2.id]
    security_groups = [aws_security_group.ecs_sg.id]
    assign_public_ip = false
  }

  # ALB にコンテナを登録（ターゲットグループ連携）
  load_balancer {
    target_group_arn = aws_lb_target_group.main_target_group.arn
    container_name   = "fastapi-app"
    container_port   = 8000
  }

  # ALBリスナー作成後に ECS サービスを作成する
  depends_on = [
    aws_lb_listener.http_listener,
    aws_lb_listener.https_listener
  ]
}

# ============================================================================
# Auto Scaling
# ============================================================================

# ECS サービスの Auto Scaling 定義（CPU 使用率に基づいてスケールイン/スケールアウト）
resource "aws_appautoscaling_target" "ecs_service_target" {
  max_capacity       = 2
  min_capacity       = 1
  resource_id        = "service/${aws_ecs_cluster.main.name}/${aws_ecs_service.main.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

resource "aws_appautoscaling_policy" "cpu_scaling" {
  name                  = "${var.project_prefix}-cpu-scaling-policy"
  policy_type           = "TargetTrackingScaling"
  resource_id           = aws_appautoscaling_target.ecs_service_target.resource_id
  scalable_dimension    = aws_appautoscaling_target.ecs_service_target.scalable_dimension
  service_namespace     = aws_appautoscaling_target.ecs_service_target.service_namespace
  
  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
    target_value       = 50.0
    scale_in_cooldown  = 60
    scale_out_cooldown = 60
  }
}

