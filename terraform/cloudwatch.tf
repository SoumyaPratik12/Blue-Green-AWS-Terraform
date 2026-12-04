locals {
  monitored_target_groups = {
    blue  = aws_lb_target_group.blue
    green = aws_lb_target_group.green
  }
}

resource "aws_cloudwatch_metric_alarm" "unhealthy_hosts" {
  for_each = local.monitored_target_groups

  alarm_name          = "${local.prefix}-${each.key}-unhealthy-hosts"
  alarm_description   = "Alarm when the ${each.key} target group has one or more unhealthy targets."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  datapoints_to_alarm = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    LoadBalancer = aws_lb.app.arn_suffix
    TargetGroup  = each.value.arn_suffix
  }

  tags = {
    Name        = "${local.prefix}-${each.key}-unhealthy-hosts"
    Environment = var.environment
    Project     = var.project_name
  }
}

resource "aws_cloudwatch_metric_alarm" "target_5xx" {
  for_each = local.monitored_target_groups

  alarm_name          = "${local.prefix}-${each.key}-target-5xx"
  alarm_description   = "Alarm when the ${each.key} target group returns HTTP 5xx responses."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HTTPCode_Target_5XX_Count"
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 2
  datapoints_to_alarm = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    LoadBalancer = aws_lb.app.arn_suffix
    TargetGroup  = each.value.arn_suffix
  }

  tags = {
    Name        = "${local.prefix}-${each.key}-target-5xx"
    Environment = var.environment
    Project     = var.project_name
  }
}

resource "aws_cloudwatch_metric_alarm" "load_balancer_5xx" {
  alarm_name          = "${local.prefix}-alb-5xx"
  alarm_description   = "Alarm when the application load balancer returns HTTP 5xx responses."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HTTPCode_ELB_5XX_Count"
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 2
  datapoints_to_alarm = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    LoadBalancer = aws_lb.app.arn_suffix
  }

  tags = {
    Name        = "${local.prefix}-alb-5xx"
    Environment = var.environment
    Project     = var.project_name
  }
}
