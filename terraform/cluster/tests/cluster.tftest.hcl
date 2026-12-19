# Testes sem AWS: provedores mockados; as subnets vem de override_data.
mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }
  mock_data "aws_vpc" {
    defaults = {
      id = "vpc-0123456789abcdef0"
    }
  }
  mock_data "aws_subnets" {
    defaults = {
      ids = ["subnet-aaa", "subnet-bbb", "subnet-eee"]
    }
  }
  mock_resource "aws_eks_cluster" {
    defaults = {
      endpoint = "https://exemplo.eks.us-east-1.amazonaws.com"
      vpc_config = [{
        cluster_security_group_id = "sg-0123456789abcdef0"
      }]
      certificate_authority = [{
        data = "ZXhlbXBsbw=="
      }]
    }
  }
  mock_resource "aws_lb" {
    defaults = {
      dns_name = "fiapx-nlb-exemplo.elb.us-east-1.amazonaws.com"
    }
  }
}

mock_provider "helm" {}

override_data {
  target = data.aws_subnet.default["subnet-aaa"]
  values = {
    id                = "subnet-aaa"
    availability_zone = "us-east-1a"
  }
}

override_data {
  target = data.aws_subnet.default["subnet-bbb"]
  values = {
    id                = "subnet-bbb"
    availability_zone = "us-east-1b"
  }
}

override_data {
  target = data.aws_subnet.default["subnet-eee"]
  values = {
    id                = "subnet-eee"
    availability_zone = "us-east-1e"
  }
}

run "plano_padrao" {
  command = plan

  assert {
    condition     = aws_eks_cluster.this.name == "fiapx" && aws_eks_cluster.this.version == "1.37"
    error_message = "Cluster deve se chamar fiapx e usar a versão fixada 1.37."
  }

  assert {
    condition     = aws_launch_template.nodes.metadata_options[0].http_tokens == "required" && aws_launch_template.nodes.metadata_options[0].http_put_response_hop_limit == 2
    error_message = "IMDSv2 obrigatório com hop limit 2 (pods e KEDA usam a LabRole do nó)."
  }

  assert {
    condition     = one(aws_launch_template.nodes.block_device_mappings).ebs[0].volume_size == 50 && one(aws_launch_template.nodes.block_device_mappings).ebs[0].volume_type == "gp3"
    error_message = "Disco do nó: 50 GiB gp3."
  }

  assert {
    condition     = aws_eks_node_group.this.node_group_name == "fiapx-nodes" && aws_eks_node_group.this.instance_types == tolist(["t3.medium"])
    error_message = "Node group fiapx-nodes com t3.medium."
  }

  assert {
    condition     = aws_eks_node_group.this.scaling_config[0].desired_size == 3 && aws_eks_node_group.this.scaling_config[0].min_size == 1 && aws_eks_node_group.this.scaling_config[0].max_size == 3
    error_message = "Node group com desired 3, min 1 e max 3."
  }

  assert {
    condition     = length(local.subnet_ids) == 2 && !contains(local.subnet_ids, "subnet-eee")
    error_message = "A subnet da us-east-1e deve ser excluída."
  }

  assert {
    condition     = aws_lb.this.name == "fiapx-nlb" && aws_lb_target_group.traefik.name == "fiapx-traefik" && aws_security_group.nlb.name == "fiapx-nlb"
    error_message = "Nomes do NLB, do target group e do SG."
  }

  assert {
    condition     = aws_lb_target_group.traefik.port == 30090 && aws_lb_listener.http.port == 80
    error_message = "Listener 80 do NLB para o NodePort 30090."
  }

  assert {
    condition     = helm_release.traefik.version == "43.1.0" && strcontains(helm_release.traefik.values[0], "NodePort") && strcontains(helm_release.traefik.values[0], "30090")
    error_message = "Traefik fixado em 43.1.0, tipo NodePort e porta 30090."
  }

  assert {
    condition = (
      yamldecode(helm_release.traefik.values[0]).resources.requests.cpu == "100m" &&
      yamldecode(helm_release.traefik.values[0]).resources.requests.memory == "64Mi" &&
      !can(yamldecode(helm_release.traefik.values[0]).resources.limits)
    )
    error_message = "Traefik com requests de 100m/64Mi e sem limites (F4-k)."
  }

  assert {
    condition     = helm_release.keda.version == "2.21.1" && helm_release.keda.namespace == "keda" && helm_release.keda.atomic
    error_message = "KEDA com versão fixada, namespace keda e atomic."
  }

  assert {
    condition = alltrue([
      aws_ssm_parameter.cluster_name.name == "/fiapx/cluster/nome",
      aws_ssm_parameter.nlb_dns.name == "/fiapx/cluster/nlb-dns",
      aws_ssm_parameter.vpc_id.name == "/fiapx/cluster/vpc-id",
      aws_ssm_parameter.subnet_ids.name == "/fiapx/cluster/subnet-ids",
      aws_ssm_parameter.node_security_group_id.name == "/fiapx/cluster/node-security-group-id",
    ])
    error_message = "Os 5 parâmetros /fiapx/cluster/* da convenção."
  }

  assert {
    condition     = aws_ssm_parameter.subnet_ids.type == "StringList" && aws_ssm_parameter.cluster_name.type == "String"
    error_message = "subnet-ids é StringList; os demais, String."
  }
}
