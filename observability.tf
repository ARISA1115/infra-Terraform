# 監視・ログ関連リソースの定義
# CloudWatch Logs など観測性に関するリソースを集約

# CloudWatch Logs グループの定義（ECS タスク用）
resource "aws_cloudwatch_log_group" "ecs_logs" {
  name              = "/ecs/datadog"
  retention_in_days = 7

  tags = {
    Name = "${var.project_prefix}-ecs-logs"
  }
}

