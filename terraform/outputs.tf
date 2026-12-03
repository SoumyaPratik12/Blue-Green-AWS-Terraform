output "application_url" {
  value = "http://${aws_lb.app.dns_name}"
}
output "blue_target_group_arn" {
  value = aws_lb_target_group.blue.arn
}
output "green_target_group_arn" {
  value = aws_lb_target_group.green.arn
}
output "active_color" {
  value = var.active_color
}
