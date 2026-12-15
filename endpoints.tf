##
# (c) 2021-2025
#     Cloud Ops Works LLC - https://cloudops.works/
#     Find us on:
#       GitHub: https://github.com/cloudopsworks
#       WebSite: https://cloudops.works
#     Distributed Under Apache v2.0 License
#

locals {
  # Gateway endpoints only take effect on the route tables they are associated with.
  # distinct(): the VPC module returns the private route tables as database ones when there are no database subnets.
  gateway_endpoint_route_table_ids = distinct(concat(
    module.vpc.private_route_table_ids,
    module.vpc.database_route_table_ids,
    module.vpc.intra_route_table_ids
  ))
  default_endpoints = {
    # VPC endpoint for S3
    s3 = {
      service             = "s3"
      service_type        = "Gateway"
      private_dns_enabled = true
      route_table_ids     = local.gateway_endpoint_route_table_ids
      tags = merge(
        { Name = "${local.system_name}-s3-vpc-endpoint" },
        local.all_tags
      )
    }
  }
  custom_endpoints = {
    for e in var.endpoint_services : e.name => {
      service             = e.name
      service_type        = try(e.type, "Interface")
      private_dns_enabled = try(e.private_dns, false)
      policy              = try(e.policy, false) ? data.aws_iam_policy_document.generic_endpoint_policy.json : null
      subnet_ids = try(e.type, "Interface") == "Interface" ? (
        try(e.subnets, "private") == "private" ? module.vpc.private_subnets : module.vpc.intra_subnets
      ) : null
      route_table_ids = try(e.type, "Interface") == "Gateway" ? local.gateway_endpoint_route_table_ids : null
      dns_options = try(e.type, "Interface") == "Interface" ? {
        private_dns_only_for_inbound_resolver_endpoint = try(e.dns_only_for_inbound, null)
      } : {}
      tags = merge(
        { Name = "${local.system_name}-${e.name}-vpc-endpoint" },
        local.all_tags
      )
    }
  }
  endpoints = merge(var.vpc.default_endpoint.enabled ? local.default_endpoints : {}, local.custom_endpoints)
}

data "aws_iam_policy_document" "generic_endpoint_policy" {
  # Endpoint policies deny by default, so the Deny below needs a matching Allow.
  statement {
    effect    = "Allow"
    actions   = ["*"]
    resources = ["*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }

  statement {
    effect    = "Deny"
    actions   = ["*"]
    resources = ["*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "StringNotEquals"
      variable = "aws:SourceVpc"

      values = [module.vpc.vpc_id]
    }
  }
}

module "vpc_endpoints" {
  depends_on = [
    aws_security_group.endpoints,
    module.vpc
  ]
  source  = "terraform-aws-modules/vpc/aws//modules/vpc-endpoints"
  version = "~> 6.0"

  vpc_id             = module.vpc.vpc_id
  security_group_ids = [aws_security_group.endpoints.id]
  endpoints          = local.endpoints
  tags               = local.all_tags
}