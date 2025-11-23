# Lambda 関連リソースの定義
# Lambda 関数、EventBridge、関連するリソースを集約

# Lambda用の実行時変数を locals で定義
locals {
  ecs_cluster_name         = aws_ecs_cluster.main.name
  ecs_task_definition_name = aws_ecs_task_definition.main.family
  private_subnet_ids       = [
    aws_subnet.private1.id,
    aws_subnet.private2.id,
    aws_subnet.private3.id,
    aws_subnet.private4.id
  ]
}

# ============================================================================
# Lambda 関数
# ============================================================================

# Lambda 関数を zip ファイルからデプロイする定義
resource "aws_lambda_function" "ecs_runtask_lambda" {
  function_name = var.lambda_function_name
  description   = "Invoke ECS RunTask for DB migration"

  # 事前にzip化したLambda関数のコードを指定
  filename         = "${path.module}/lambda/ecs_runtask.zip"  
  source_code_hash = filebase64sha256("${path.module}/lambda/ecs_runtask.zip")

  handler = "ecs_runtask.lambda_handler"
  runtime = "python3.11"

  role = aws_iam_role.lambda_execution_role.arn

  environment {
    variables = {
      ECS_CLUSTER_NAME     = local.ecs_cluster_name
      ECS_TASK_DEFINITION  = local.ecs_task_definition_name
      SUBNETS              = join(",", local.private_subnet_ids)
      SECURITY_GROUPS      = join(",", [aws_security_group.ecs_sg.id])
      ASSIGN_PUBLIC_IP     = "false"
    }
  }

  timeout = 60
  memory_size = 128
}

# ============================================================================
# EventBridge
# ============================================================================

# EventBridge スケジュールルールの定義（毎日3時に実行）
resource "aws_cloudwatch_event_rule" "daily_maintenance_trigger" {
  name                = "${var.project_prefix}-ecs-daily-runtask"
  description         = "Trigger ECS RunTask daily at 3:00 AM JST"
  schedule_expression = "cron(0 18 * * ? *)" # JST 3:00 = UTC 18:00
}

# イベントターゲット（Lambda関数をターゲットに指定）
resource "aws_cloudwatch_event_target" "ecs_runtask_lambda_target" {
  rule      = aws_cloudwatch_event_rule.daily_maintenance_trigger.name
  target_id = "InvokeLambda"
  arn       = aws_lambda_function.ecs_runtask_lambda.arn
}

# Lambda の許可設定（EventBridge からの呼び出しを許可）
resource "aws_lambda_permission" "allow_eventbridge_to_invoke_lambda" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.ecs_runtask_lambda.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.daily_maintenance_trigger.arn
}
