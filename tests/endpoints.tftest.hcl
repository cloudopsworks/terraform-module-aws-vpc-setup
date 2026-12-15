##
# (c) 2021-2026
#     Cloud Ops Works LLC - https://cloudops.works/
#     Find us on:
#       GitHub: https://github.com/cloudopsworks
#       WebSite: https://cloudops.works
#     Distributed Under Apache v2.0 License
#

# Plan-only tests: no cloud credentials required.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/mock"
    }
  }
  mock_resource "aws_cloudwatch_log_group" {
    defaults = {
      arn = "arn:aws:logs:us-east-1:123456789012:log-group:mock"
    }
  }
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}
mock_provider "cloudinit" {}
mock_provider "tls" {}
mock_provider "local" {}
mock_provider "archive" {}

override_module {
  target = module.vpc
  outputs = {
    vpc_id                   = "vpc-0123456789abcdef0"
    vpc_cidr_block           = "10.0.0.0/16"
    public_subnets           = ["subnet-public1"]
    private_subnets          = ["subnet-private1", "subnet-private2"]
    database_subnets         = ["subnet-database1"]
    intra_subnets            = ["subnet-intra1"]
    natgw_interface_ids      = ["eni-nat1"]
    nat_public_ips           = ["203.0.113.1"]
    public_route_table_ids   = ["rtb-public1"]
    private_route_table_ids  = ["rtb-private1", "rtb-private2"]
    database_route_table_ids = ["rtb-database1"]
    intra_route_table_ids    = ["rtb-intra1"]
  }
}

variables {
  org = {
    organization_name = "example"
    organization_unit = "devops"
    environment_type  = "production"
    environment_name  = "prod"
  }
  vpc = {
    cidr_block         = "10.0.0.0/16"
    availability_zones = ["us-east-1a", "us-east-1b"]
    subnet_cidr_blocks = {
      public   = ["10.0.1.0/26"]
      private  = ["10.0.8.0/21", "10.0.16.0/21"]
      database = ["10.0.2.0/26"]
      intra    = ["10.0.3.0/26"]
    }
  }
}

run "default_s3_endpoint_is_associated_with_route_tables" {
  command = plan

  assert {
    condition = toset(module.vpc_endpoints.endpoints["s3"].route_table_ids) == toset([
      "rtb-private1", "rtb-private2", "rtb-database1", "rtb-intra1"
    ])
    error_message = "The default S3 gateway endpoint must be associated with the private, database and intra route tables."
  }
}

run "custom_endpoints_are_associated_by_type" {
  command = plan

  variables {
    endpoint_services = [
      { name = "dynamodb", type = "Gateway", policy = true },
      { name = "ssm" },
      { name = "ec2messages", type = "Interface", subnets = "intra" },
    ]
  }

  assert {
    condition = toset(module.vpc_endpoints.endpoints["dynamodb"].route_table_ids) == toset([
      "rtb-private1", "rtb-private2", "rtb-database1", "rtb-intra1"
    ])
    error_message = "Custom gateway endpoints must be associated with the private, database and intra route tables."
  }

  assert {
    condition     = toset(module.vpc_endpoints.endpoints["ssm"].subnet_ids) == toset(["subnet-private1", "subnet-private2"])
    error_message = "Interface endpoints must be placed in the private subnets by default."
  }

  assert {
    condition     = toset(module.vpc_endpoints.endpoints["ec2messages"].subnet_ids) == toset(["subnet-intra1"])
    error_message = "Interface endpoints with subnets = intra must be placed in the intra subnets."
  }
}

run "endpoint_policy_allows_traffic_from_the_vpc" {
  command = plan

  assert {
    condition     = toset(data.aws_iam_policy_document.generic_endpoint_policy.statement[*].effect) == toset(["Allow", "Deny"])
    error_message = "The endpoint policy needs an Allow statement: with only a Deny, every request is implicitly denied."
  }
}

run "default_s3_endpoint_can_be_disabled" {
  command = plan

  variables {
    vpc = {
      cidr_block         = "10.0.0.0/16"
      availability_zones = ["us-east-1a"]
      default_endpoint   = { enabled = false }
    }
  }

  assert {
    condition     = length(module.vpc_endpoints.endpoints) == 0
    error_message = "No endpoints may be created when the default endpoint is disabled and none are requested."
  }
}
