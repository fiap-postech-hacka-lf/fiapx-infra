#!/usr/bin/env bash
# Lista os recursos que sobraram na conta depois do destruir-ambiente (só leitura).
# Ignora os recursos do próprio Academy (Lambdas, tópico RedshiftSNS etc.: nenhum tem o
# prefixo fiapx). Os persistentes esperados (convenções 3.4) são listados à parte e NÃO
# fazem o script falhar: bucket de state, pool do Cognito, HTTP API, 2 secrets, parâmetros
# /fiapx/identidade/ e /fiapx/borda/ e o log group da API.
#
# Uso: scripts/verificar-orfaos.sh
# Saída: 0 sem órfãos, 1 com órfãos, 2 se não conseguir consultar a conta.
# Variáveis: AWS_REGION (padrão us-east-1)
set -euo pipefail

export AWS_DEFAULT_REGION="${AWS_REGION:-us-east-1}"
export AWS_PAGER=""

if ! conta=$(aws sts get-caller-identity --query Account --output text 2>&1); then
  echo "Credenciais AWS inválidas ou expiradas: rode scripts/atualizar-credenciais.sh. Detalhe: $conta" >&2
  exit 2
fi
echo "Conta $conta, região $AWS_DEFAULT_REGION"

total=0

# consultar <descrição> <comando aws ...>: imprime os itens (um por linha) em $ITENS.
consultar() {
  local descricao="$1" saida
  shift
  if ! saida=$("$@" --output text 2>&1); then
    echo "ERRO ao listar $descricao: $saida" >&2
    exit 2
  fi
  ITENS=$(tr '\t' ' ' <<< "$saida" | sed '/^None$/d; /^[[:space:]]*$/d')
}

# checar <descrição> <comando aws ...>: qualquer item encontrado é órfão.
checar() {
  local descricao="$1"
  consultar "$@"
  if [[ -z "$ITENS" ]]; then
    printf 'OK     %s\n' "$descricao"
  else
    local n
    n=$(wc -l <<< "$ITENS")
    total=$((total + n))
    printf 'ORFAO  %s (%d)\n' "$descricao" "$n"
    while IFS= read -r item; do
      printf '         %s\n' "$item"
    done <<< "$ITENS"
  fi
}

# persistente <descrição> <comando aws ...>: informa, sem contar como órfão.
persistente() {
  local descricao="$1"
  consultar "$@"
  if [[ -z "$ITENS" ]]; then
    printf 'AUSENTE %s\n' "$descricao"
  else
    printf 'ESPERADO %s\n' "$descricao"
    while IFS= read -r item; do
      printf '         %s\n' "$item"
    done <<< "$ITENS"
  fi
}

vpc=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[0].VpcId' --output text)

echo
echo "-- Efêmeros (qualquer item é órfão)"
checar "clusters EKS" \
  aws eks list-clusters --query 'clusters[]'
checar "load balancers" \
  aws elbv2 describe-load-balancers --query 'LoadBalancers[].[LoadBalancerName,DNSName]'
checar "target groups" \
  aws elbv2 describe-target-groups --query 'TargetGroups[].TargetGroupName'
checar "instâncias EC2 do cluster" \
  aws ec2 describe-instances \
    --filters Name=tag-key,Values=eks:cluster-name Name=instance-state-name,Values=pending,running,stopping,stopped \
    --query 'Reservations[].Instances[].[InstanceId,State.Name]'
checar "auto scaling groups eks-*" \
  aws autoscaling describe-auto-scaling-groups \
    --query "AutoScalingGroups[?starts_with(AutoScalingGroupName, 'eks-')].AutoScalingGroupName"
checar "ENIs available na VPC default" \
  aws ec2 describe-network-interfaces --filters "Name=vpc-id,Values=$vpc" Name=status,Values=available \
    --query 'NetworkInterfaces[].[NetworkInterfaceId,Description]'
checar "volumes EBS available" \
  aws ec2 describe-volumes --filters Name=status,Values=available --query 'Volumes[].[VolumeId,Size]'
checar "security groups fiapx-*/eks-cluster-sg-*" \
  aws ec2 describe-security-groups \
    --query "SecurityGroups[?starts_with(GroupName, 'fiapx-') || starts_with(GroupName, 'eks-cluster-sg-')].[GroupId,GroupName]"
checar "launch templates fiapx-*/eks-*" \
  aws ec2 describe-launch-templates \
    --query "LaunchTemplates[?starts_with(LaunchTemplateName, 'fiapx-') || starts_with(LaunchTemplateName, 'eks-')].LaunchTemplateName"
checar "Elastic IPs" \
  aws ec2 describe-addresses --query 'Addresses[].[AllocationId,PublicIp]'
checar "instâncias RDS fiapx-*" \
  aws rds describe-db-instances --query "DBInstances[?starts_with(DBInstanceIdentifier, 'fiapx-')].DBInstanceIdentifier"
checar "DB subnet groups fiapx-*" \
  aws rds describe-db-subnet-groups --query "DBSubnetGroups[?starts_with(DBSubnetGroupName, 'fiapx-')].DBSubnetGroupName"
checar "repositórios ECR fiapx-*" \
  aws ecr describe-repositories --query "repositories[?starts_with(repositoryName, 'fiapx-')].repositoryName"
checar "filas SQS fiapx-*" \
  aws sqs list-queues --query "QueueUrls[?contains(@, '/fiapx-')]"
checar "tópicos SNS fiapx-*" \
  aws sns list-topics --query "Topics[?contains(TopicArn, ':fiapx-')].TopicArn"
checar "tabelas DynamoDB fiapx-*" \
  aws dynamodb list-tables --query "TableNames[?starts_with(@, 'fiapx-')]"
checar "buckets fiapx-videos-*/fiapx-poc-*" \
  aws s3api list-buckets --query "Buckets[?starts_with(Name, 'fiapx-videos-') || starts_with(Name, 'fiapx-poc-')].Name"
checar "stacks do CloudFormation fiapx-* (fora DELETE_COMPLETE)" \
  aws cloudformation list-stacks \
    --stack-status-filter CREATE_IN_PROGRESS CREATE_FAILED CREATE_COMPLETE ROLLBACK_IN_PROGRESS ROLLBACK_FAILED ROLLBACK_COMPLETE DELETE_IN_PROGRESS DELETE_FAILED UPDATE_IN_PROGRESS UPDATE_COMPLETE_CLEANUP_IN_PROGRESS UPDATE_COMPLETE UPDATE_FAILED UPDATE_ROLLBACK_IN_PROGRESS UPDATE_ROLLBACK_FAILED UPDATE_ROLLBACK_COMPLETE_CLEANUP_IN_PROGRESS UPDATE_ROLLBACK_COMPLETE REVIEW_IN_PROGRESS IMPORT_IN_PROGRESS IMPORT_COMPLETE IMPORT_ROLLBACK_IN_PROGRESS IMPORT_ROLLBACK_FAILED IMPORT_ROLLBACK_COMPLETE \
    --query "StackSummaries[?starts_with(StackName, 'fiapx-')].[StackName,StackStatus]"
checar "secrets fiapx-* efêmeros" \
  aws secretsmanager list-secrets \
    --query "SecretList[?starts_with(Name, 'fiapx-') && Name != 'fiapx-notificacao-smtp' && Name != 'fiapx-usuarios-teste'].Name"
checar "parâmetros SSM /fiapx/cluster/, /fiapx/mensageria/ e /fiapx/videos/" \
  aws ssm describe-parameters \
    --parameter-filters "Key=Name,Option=BeginsWith,Values=/fiapx/cluster/,/fiapx/mensageria/,/fiapx/videos/" \
    --query 'Parameters[].Name'
checar "log groups fiapx-* efêmeros" \
  aws logs describe-log-groups \
    --query "logGroups[?contains(logGroupName, 'fiapx') && logGroupName != '/aws/apigateway/fiapx-api'].logGroupName"

echo
echo "-- Persistentes esperados (não fazem o script falhar)"
persistente "bucket de state" \
  aws s3api list-buckets --query "Buckets[?starts_with(Name, 'fiapx-tfstate-')].Name"
persistente "user pools do Cognito" \
  aws cognito-idp list-user-pools --max-results 20 --query "UserPools[?starts_with(Name, 'fiapx-')].[Id,Name]"
persistente "HTTP APIs fiapx-*" \
  aws apigatewayv2 get-apis --query "Items[?starts_with(Name, 'fiapx-')].[ApiId,Name]"
persistente "secrets persistentes" \
  aws secretsmanager list-secrets \
    --query "SecretList[?Name == 'fiapx-notificacao-smtp' || Name == 'fiapx-usuarios-teste'].Name"
persistente "parâmetros SSM /fiapx/identidade/ e /fiapx/borda/" \
  aws ssm describe-parameters \
    --parameter-filters "Key=Name,Option=BeginsWith,Values=/fiapx/identidade/,/fiapx/borda/" \
    --query 'Parameters[].Name'
persistente "log group da API" \
  aws logs describe-log-groups --log-group-name-prefix /aws/apigateway/fiapx-api --query 'logGroups[].logGroupName'

echo
if [[ "$total" -eq 0 ]]; then
  echo "Nenhum recurso órfão."
  exit 0
fi
echo "$total recurso(s) órfão(s)."
exit 1
