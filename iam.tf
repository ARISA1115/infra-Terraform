# IAM 関連リソースの定義
# ECS、Lambda など各サービスの IAM ロールとポリシーを集約

# ============================================================================
# ECS 関連 IAM
# ============================================================================

# ECS タスク実行ロールの定義（タスクが必要な AWS サービスへアクセスするための IAM ロール）
resource "aws_iam_role" "ecs_task_execution_role" {
  name = "${var.project_prefix}-ecs-task-execution-role"

  # ECS タスクがこのロールを引き受けるための信頼ポリシー
  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect    = "Allow",
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        },
        Action = "sts:AssumeRole"
      }
    ]
  })
}

# タスク実行時に必要な操作を許可するIAMポリシー
resource "aws_iam_policy" "ecs_task_execution_policy" {
  name = "${var.project_prefix}-ecs-task-execution-policy"

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "ecr:GetAuthorizationToken",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "logs:CreateLogStream",
          "logs:PutLogEvents",
          "s3:GetObject",
          "secretsmanager:GetSecretValue"
        ],
        Resource = "*"
      }
    ]
  })
}

# ECS タスク実行ロールにポリシーをアタッチ
resource "aws_iam_role_policy_attachment" "ecs_task_execution_role_policy_attachment" {
  role       = aws_iam_role.ecs_task_execution_role.name
  policy_arn = aws_iam_policy.ecs_task_execution_policy.arn
}

# ECS Exec用のタスクロール
resource "aws_iam_role" "ecs_task_role" {
  name = "${var.project_prefix}-ecs-task-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect    = "Allow",
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        },
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_task_role_ssm" {
  role       = aws_iam_role.ecs_task_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Bedrock 用のポリシーを作成
resource "aws_iam_policy" "ecs_bedrock_policy" {
  name = "${var.project_prefix}-ecs-bedrock-policy"

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "bedrock:ListFoundationModels"
        ],
        Resource = "*"
      }
    ]
  })
}

# ECS タスクロールに Bedrock ポリシーをアタッチ
resource "aws_iam_role_policy_attachment" "ecs_task_role_bedrock" {
  role       = aws_iam_role.ecs_task_role.name
  policy_arn = aws_iam_policy.ecs_bedrock_policy.arn
}

# ============================================================================
# Lambda 関連 IAM
# ============================================================================

# AWSアカウントIDを取得（ロールARNを構築するため）
data "aws_caller_identity" "current" {}

# Lambda用IAMロール（ECS RunTask実行用）
resource "aws_iam_role" "lambda_execution_role" {
  name = "${var.project_prefix}-lambda-execution-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Action = "sts:AssumeRole",
        Effect = "Allow",
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

# Lambda用ポリシー（CloudWatch Logs, ECS RunTask, iam:PassRole）
resource "aws_iam_policy" "lambda_ecs_policy" {
  name        = "${var.project_prefix}-lambda-ecs-policy"
  description = "Policy for Lambda to run ECS tasks"

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ],
        Resource = "arn:aws:logs:*:*:*"
      },
      {
        Effect = "Allow",
        Action = [
          "ecs:RunTask",
          "ecs:DescribeTasks",
          "ecs:DescribeTaskDefinition"
        ],
        Resource = "*"
      },
      {
        Effect = "Allow",
        Action = "iam:PassRole",
        Resource = [
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.project_prefix}-ecs-task-role",
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.project_prefix}-ecs-task-execution-role"
        ]
      }
    ]
  })
}

# ロールにポリシーをアタッチ
resource "aws_iam_role_policy_attachment" "lambda_ecs_policy_attachment" {
  role       = aws_iam_role.lambda_execution_role.name
  policy_arn = aws_iam_policy.lambda_ecs_policy.arn
}

