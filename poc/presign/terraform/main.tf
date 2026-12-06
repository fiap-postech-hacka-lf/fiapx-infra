# Recursos temporários da PoC da URL pré-assinada (T3.09), apagados no fim da J2.
data "aws_caller_identity" "atual" {}

# A SCP do Academy nega s3:GetBucketObjectLockConfiguration, que o provider lê em todo
# aws_s3_bucket: o bucket é criado pelo CloudFormation. Esvaziar antes do destroy.
resource "aws_cloudformation_stack" "bucket" {
  name = "fiapx-poc-bucket"
  template_body = jsonencode({
    Resources = {
      Bucket = {
        Type       = "AWS::S3::Bucket"
        Properties = { BucketName = "fiapx-poc-${data.aws_caller_identity.atual.account_id}" }
      }
    }
    Outputs = {
      Nome = { Value = { Ref = "Bucket" } }
      Arn  = { Value = { "Fn::GetAtt" = ["Bucket", "Arn"] } }
    }
  })
}

locals {
  bucket     = aws_cloudformation_stack.bucket.outputs["Nome"]
  bucket_arn = aws_cloudformation_stack.bucket.outputs["Arn"]
}

resource "aws_s3_bucket_public_access_block" "poc" {
  bucket                  = local.bucket
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "poc" {
  bucket = local.bucket
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

data "aws_iam_policy_document" "somente_https" {
  statement {
    sid       = "SomenteHttps"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [local.bucket_arn, "${local.bucket_arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "poc" {
  bucket     = local.bucket
  policy     = data.aws_iam_policy_document.somente_https.json
  depends_on = [aws_s3_bucket_public_access_block.poc]
}

resource "aws_s3_bucket_cors_configuration" "poc" {
  bucket = local.bucket
  cors_rule {
    allowed_origins = [var.origem_cors]
    allowed_methods = ["PUT", "POST", "GET"]
    allowed_headers = ["Content-Type", "If-None-Match"]
    expose_headers  = ["ETag"]
    max_age_seconds = 300
  }
}

resource "aws_sqs_queue" "uploads" {
  name                    = "fiapx-poc-uploads"
  sqs_managed_sse_enabled = true
}

data "aws_iam_policy_document" "s3_envia" {
  statement {
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.uploads.arn]
    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [local.bucket_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.atual.account_id]
    }
  }
}

resource "aws_sqs_queue_policy" "uploads" {
  queue_url = aws_sqs_queue.uploads.id
  policy    = data.aws_iam_policy_document.s3_envia.json
}

resource "aws_s3_bucket_notification" "uploads" {
  bucket = local.bucket
  queue {
    queue_arn     = aws_sqs_queue.uploads.arn
    events        = ["s3:ObjectCreated:*"]
    filter_prefix = "videos/"
  }
  depends_on = [aws_sqs_queue_policy.uploads]
}
