output "random_suffix" {
  value = local.random_suffix
}

output "scripts_bucket_name" {
  value = aws_s3_bucket.scripts.bucket
}

output "scripts_bucket_arn" {
  value = aws_s3_bucket.scripts.arn
}

output "scripts_bucket_region" {
  value = data.aws_region.current.name
}

output "scripts_bucket_regional_domain_name" {
  value = aws_s3_bucket.scripts.bucket_regional_domain_name
}

output "output_bucket_name" {
  value = aws_s3_bucket.output.bucket
}

output "output_bucket_arn" {
  value = aws_s3_bucket.output.arn
}

output "output_bucket_region" {
  value = data.aws_region.current.name
}

output "output_bucket_regional_domain_name" {
  value = aws_s3_bucket.output.bucket_regional_domain_name
}

output "glue_test_script_s3_uri" {
  value = "s3://${aws_s3_bucket.scripts.bucket}/${aws_s3_object.glue_test_script.key}"
}

output "rds_instance_address" {
  value = aws_db_instance.main.address
}

output "rds_instance_arn" {
  value = aws_db_instance.main.arn
}

output "rds_instance_endpoint" {
  value = aws_db_instance.main.endpoint
}

output "rds_instance_port" {
  value = aws_db_instance.main.port
}

output "rds_instance_id" {
  value = aws_db_instance.main.id
}

output "rds_instance_username" {
  value = aws_db_instance.main.username
}

output "glue_job_arn" {
  value = aws_glue_job.etl.arn
}

output "glue_job_name" {
  value = aws_glue_job.etl.id
}

output "glue_role_arn" {
  value = aws_iam_role.glue.arn
}

output "glue_connection_name" {
  value = aws_glue_connection.main.name
}

output "vpc_id" {
  value = aws_vpc.main.id
}

output "private_subnet_id" {
  value = aws_subnet.private.id
}

output "glue_security_group_id" {
  value = aws_security_group.glue.id
}

output "rds_security_group_id" {
  value = aws_security_group.rds.id
}
