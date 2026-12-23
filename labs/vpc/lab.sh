#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154
# (SC2034 : ces variables sont lues par labs/_lib/*.sh ; SC2154 : ACCOUNT_ID, GO et TOUT viennent de preparer.sh et nettoyer.sh.)
#
# Paramètres de l'atelier VPC, lus par « ./atelier.sh preparer vpc … » et « ./atelier.sh nettoyer vpc … ».
# Ce fichier est sourcé, pas exécuté : il définit des variables et des fonctions. Politique étudiante :
# iam_policies/Atelier-VPC-Etudiant.json ; la logique commune est dans labs/_lib/ (docs/ajouter-un-atelier.md).
#
# UN SEUL VPC, partagé par toute la classe : le quota AWS est de 5 VPC, 5 adresses IP Elastic et 5 endpoints EC2
# Instance Connect par Région. Le prof possède ce qui est commun (VPC, passerelle Internet, NAT, endpoints) ; chaque
# étudiant crée ses sous-réseaux, tables de routage, ACL, groupes de sécurité, instances et journaux de flux.
#
#   PROF_USER=prof-<prénom> ./atelier.sh preparer vpc etudiants.csv          # sans NAT Gateway (rien de facturé)
#   NAT=1 PROF_USER=prof-<prénom> ./atelier.sh preparer vpc etudiants.csv    # crée aussi la NAT (partie F), facturée à l'heure
#   ./atelier.sh nettoyer vpc --go            # ressources des étudiants + NAT ; le VPC partagé, gratuit, reste
#   ./atelier.sh nettoyer vpc --go --tout     # supprime aussi le VPC partagé et les comptes des étudiants

LAB_NAME="VPC"                                 # politique Atelier-VPC-Etudiant, groupe Atelier-VPC-Etudiants
REGION="eu-west-3"                             # Région de travail de l'atelier
REGIONS="eu-west-3 us-east-1"                  # nettoyage : Régions où les étudiants ont pu créer des ressources

VPC_NOM="atelier-vpc"
ROLE_FLUX="Atelier-VPC-FluxLogs"               # rôle que les étudiants choisissent pour leurs journaux de flux

# vpc_q <sous-commande ec2…> : requête EC2 dans la Région de l'atelier, sortie texte
vpc_q() { aws ec2 "$@" --region "$REGION" --output text; }
vpc_id() { vpc_q describe-vpcs --filters Name=tag:Name,Values="$VPC_NOM" --query 'Vpcs[0].VpcId'; }
# balises <type> <nom> [partage] : --tag-specifications
balises() { printf 'ResourceType=%s,Tags=[{Key=Name,Value=%s}%s]' "$1" "$2" "${3:+,{Key=atelier-partage,Value=oui\}}"; }

# sous_reseau <vpc> <nom> <cidr> : crée le sous-réseau du prof s'il manque, affiche son identifiant
sous_reseau() {
  local id
  id="$(vpc_q describe-subnets --filters Name=vpc-id,Values="$1" Name=tag:Name,Values="$2" --query 'Subnets[0].SubnetId')"
  if [ "$id" = "None" ]; then
    id="$(vpc_q create-subnet --vpc-id "$1" --cidr-block "$3" --availability-zone "${REGION}a" \
      --tag-specifications "$(balises subnet "$2")" --query Subnet.SubnetId)"
  fi
  echo "$id"
}

lab_preparer_ressources() {
  local vpc acl igw pub eice_net rt sg eice ep nat eip

  vpc="$(vpc_id)"
  if [ "$vpc" = "None" ]; then
    vpc="$(vpc_q create-vpc --cidr-block 10.0.0.0/16 --tag-specifications "$(balises vpc "$VPC_NOM" partage)" --query Vpc.VpcId)"
    aws ec2 wait vpc-available --region "$REGION" --vpc-ids "$vpc"
    echo "VPC partagé ${VPC_NOM} créé (${vpc})."
  fi
  aws ec2 create-tags --region "$REGION" --resources "$vpc" --tags Key=atelier-partage,Value=oui
  aws ec2 modify-vpc-attribute --region "$REGION" --vpc-id "$vpc" --enable-dns-hostnames Value=true

  # ACL par défaut : balisée pour que chaque étudiant puisse y remettre SON sous-réseau (partie H)
  acl="$(vpc_q describe-network-acls --filters Name=vpc-id,Values="$vpc" Name=default,Values=true --query 'NetworkAcls[0].NetworkAclId')"
  aws ec2 create-tags --region "$REGION" --resources "$acl" \
    --tags Key=atelier-partage,Value=oui Key=Name,Value=atelier-acl-defaut

  igw="$(vpc_q describe-internet-gateways --filters Name=attachment.vpc-id,Values="$vpc" --query 'InternetGateways[0].InternetGatewayId')"
  if [ "$igw" = "None" ]; then
    igw="$(vpc_q create-internet-gateway --tag-specifications "$(balises internet-gateway atelier-igw)" \
      --query InternetGateway.InternetGatewayId)"
    aws ec2 attach-internet-gateway --region "$REGION" --internet-gateway-id "$igw" --vpc-id "$vpc"
  fi

  pub="$(sous_reseau "$vpc" atelier-public 10.0.200.0/24)"            # accueille la NAT Gateway
  eice_net="$(sous_reseau "$vpc" atelier-eice 10.0.201.0/24)"         # accueille l'endpoint Instance Connect
  rt="$(vpc_q describe-route-tables --filters Name=vpc-id,Values="$vpc" Name=tag:Name,Values=atelier-rt-public \
    --query 'RouteTables[0].RouteTableId')"
  if [ "$rt" = "None" ]; then
    rt="$(vpc_q create-route-table --vpc-id "$vpc" --tag-specifications "$(balises route-table atelier-rt-public)" \
      --query RouteTable.RouteTableId)"
    aws ec2 create-route --region "$REGION" --route-table-id "$rt" --destination-cidr-block 0.0.0.0/0 --gateway-id "$igw" >/dev/null
    aws ec2 associate-route-table --region "$REGION" --route-table-id "$rt" --subnet-id "$pub" >/dev/null
  fi

  sg="$(vpc_q describe-security-groups --filters Name=vpc-id,Values="$vpc" Name=group-name,Values=atelier-sg-eice \
    --query 'SecurityGroups[0].GroupId')"
  if [ "$sg" = "None" ]; then
    sg="$(vpc_q create-security-group --vpc-id "$vpc" --group-name atelier-sg-eice \
      --description "Atelier VPC - endpoint EC2 Instance Connect partage" \
      --tag-specifications "$(balises security-group atelier-sg-eice)" --query GroupId)"
  fi

  eice="$(vpc_q describe-instance-connect-endpoints --filters Name=vpc-id,Values="$vpc" \
    --query "InstanceConnectEndpoints[?State!='delete-complete' && State!='delete-failed'] | [0].InstanceConnectEndpointId")"
  if [ "$eice" = "None" ]; then
    eice="$(vpc_q create-instance-connect-endpoint --subnet-id "$eice_net" --security-group-ids "$sg" \
      --no-preserve-client-ip \
      --tag-specifications "$(balises instance-connect-endpoint atelier-eice partage)" \
      --query InstanceConnectEndpoint.InstanceConnectEndpointId)"
    echo "Endpoint EC2 Instance Connect en cours de création (quelques minutes)."
  else
    aws ec2 create-tags --region "$REGION" --resources "$eice" --tags Key=atelier-partage,Value=oui
  fi

  # Endpoint de passerelle S3 (gratuit), sans table de routage : le prof y ajoute les tables privées en partie G
  ep="$(vpc_q describe-vpc-endpoints --filters Name=vpc-id,Values="$vpc" Name=service-name,Values="com.amazonaws.${REGION}.s3" \
    --query 'VpcEndpoints[0].VpcEndpointId')"
  if [ "$ep" = "None" ]; then
    aws ec2 create-vpc-endpoint --region "$REGION" --vpc-id "$vpc" --vpc-endpoint-type Gateway \
      --service-name "com.amazonaws.${REGION}.s3" --tag-specifications "$(balises vpc-endpoint atelier-s3)" >/dev/null
  fi

  # Rôle des journaux de flux : écrit seulement dans les groupes /etuNN/… (le nom « Atelier- » le signale comme protégé)
  if ! aws iam get-role --role-name "$ROLE_FLUX" >/dev/null 2>&1; then
    aws iam create-role --role-name "$ROLE_FLUX" --description "Atelier VPC : journaux de flux des etudiants" \
      --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"vpc-flow-logs.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
    echo "Rôle ${ROLE_FLUX} créé."
  fi
  aws iam put-role-policy --role-name "$ROLE_FLUX" --policy-name journaux-de-flux --policy-document \
    "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":[\"logs:CreateLogGroup\",\"logs:CreateLogStream\",\"logs:PutLogEvents\",\"logs:DescribeLogGroups\",\"logs:DescribeLogStreams\"],\"Resource\":\"arn:aws:logs:*:${ACCOUNT_ID}:log-group:/etu*\"}]}"

  # NAT Gateway (partie F) : facturée à l'heure, créée seulement à la demande
  if [ "${NAT:-0}" = "1" ]; then
    nat="$(vpc_q describe-nat-gateways --filter Name=vpc-id,Values="$vpc" Name=state,Values=pending,available \
      --query 'NatGateways[0].NatGatewayId')"
    if [ "$nat" = "None" ]; then
      eip="$(vpc_q allocate-address --domain vpc --tag-specifications "$(balises elastic-ip atelier-nat)" --query AllocationId)"
      aws ec2 create-nat-gateway --region "$REGION" --subnet-id "$pub" --allocation-id "$eip" \
        --tag-specifications "$(balises natgateway atelier-nat)" >/dev/null
      echo "NAT Gateway atelier-nat en cours de création : environ 0,05 \$ par heure jusqu'au nettoyage."
    fi
  fi

  echo "VPC partagé prêt : ${vpc} (10.0.0.0/16). Bloc de l'étudiant etuNN : 10.0.NN.0/24."
  verifier_vcpu 2                              # web-public et app-privee
}

# Avant le nettoyage générique : retirer les tables des étudiants de l'endpoint S3 partagé, pour pouvoir les supprimer
lab_nettoyer_ressources() {
  local vpc ep tables
  vpc="$(vpc_id)"; [ "$vpc" = "None" ] && return 0
  ep="$(vpc_q describe-vpc-endpoints --filters Name=vpc-id,Values="$vpc" Name=service-name,Values="com.amazonaws.${REGION}.s3" \
    --query 'VpcEndpoints[0].VpcEndpointId')"
  [ "$ep" = "None" ] && return 0
  tables="$(vpc_q describe-vpc-endpoints --vpc-endpoint-ids "$ep" --query 'VpcEndpoints[0].RouteTableIds[]')"
  if [ -n "$tables" ] && [ "$tables" != "None" ]; then
    run aws ec2 modify-vpc-endpoint --region "$REGION" --vpc-endpoint-id "$ep" --remove-route-table-ids $tables
  fi
}

# Après le nettoyage générique : la NAT (facturée) à chaque fois, le reste du VPC partagé seulement avec --tout
lab_nettoyer_partage() {
  local vpc nat adresses id ep sg etat
  vpc="$(vpc_id)"
  if [ "$vpc" = "None" ]; then echo "    Pas de VPC ${VPC_NOM} : rien à faire."; return 0; fi

  nat="$(vpc_q describe-nat-gateways --filter Name=vpc-id,Values="$vpc" Name=state,Values=pending,available,failed \
    --query 'NatGateways[].NatGatewayId')"
  adresses="$(vpc_q describe-nat-gateways --filter Name=vpc-id,Values="$vpc" Name=state,Values=pending,available,failed \
    --query 'NatGateways[].NatGatewayAddresses[].AllocationId' | tr '\t' ' ')"
  for id in $nat; do run aws ec2 delete-nat-gateway --region "$REGION" --nat-gateway-id "$id"; done
  if $GO && [ -n "$nat" ]; then
    aws ec2 wait nat-gateway-deleted --region "$REGION" --nat-gateway-ids $nat \
      || echo "    (NAT pas encore supprimée : relance le nettoyage pour libérer son adresse)"
  fi
  # Adresses Elastic : celles de la NAT, puis celles restées libres après une suppression à la main
  for id in $(vpc_q describe-addresses --filters Name=tag:Name,Values=atelier-nat \
      --query 'Addresses[?AssociationId==`null`].AllocationId'); do
    case " $adresses " in *" $id "*) ;; *) adresses="$adresses $id" ;; esac
  done
  for id in $adresses; do
    [ "$id" = "None" ] || run aws ec2 release-address --region "$REGION" --allocation-id "$id"
  done

  if ! $TOUT; then echo "    Le reste du VPC partagé, gratuit, est conservé (--tout le supprime)."; return 0; fi

  ep="$(vpc_q describe-vpc-endpoints --filters Name=vpc-id,Values="$vpc" Name=service-name,Values="com.amazonaws.${REGION}.s3" \
    --query 'VpcEndpoints[0].VpcEndpointId')"
  [ "$ep" = "None" ] || run aws ec2 delete-vpc-endpoints --region "$REGION" --vpc-endpoint-ids "$ep"
  ep="$(vpc_q describe-instance-connect-endpoints --filters Name=vpc-id,Values="$vpc" \
    --query "InstanceConnectEndpoints[?State!='delete-complete'] | [0].InstanceConnectEndpointId")"
  if [ "$ep" != "None" ] && [ -n "$ep" ]; then
    run aws ec2 delete-instance-connect-endpoint --region "$REGION" --instance-connect-endpoint-id "$ep"
    if $GO; then                               # quelques minutes : le sous-réseau reste occupé jusque-là
      for _ in $(seq 1 30); do
        etat="$(vpc_q describe-instance-connect-endpoints --instance-connect-endpoint-ids "$ep" \
          --query 'InstanceConnectEndpoints[0].State' 2>/dev/null)"
        case "$etat" in delete-complete|None|"") break ;; esac
        sleep 10
      done
    fi
  fi
  for sg in $(vpc_q describe-security-groups --filters Name=vpc-id,Values="$vpc" Name=group-name,Values=atelier-sg-eice \
      --query 'SecurityGroups[].GroupId'); do
    run aws ec2 delete-security-group --region "$REGION" --group-id "$sg"
  done
  for id in $(vpc_q describe-subnets --filters Name=vpc-id,Values="$vpc" --query 'Subnets[].SubnetId'); do
    run aws ec2 delete-subnet --region "$REGION" --subnet-id "$id"
  done
  for id in $(vpc_q describe-route-tables --filters Name=vpc-id,Values="$vpc" Name=tag:Name,Values=atelier-rt-public \
      --query 'RouteTables[].RouteTableId'); do
    run aws ec2 delete-route-table --region "$REGION" --route-table-id "$id"
  done
  for id in $(vpc_q describe-internet-gateways --filters Name=attachment.vpc-id,Values="$vpc" \
      --query 'InternetGateways[].InternetGatewayId'); do
    run aws ec2 detach-internet-gateway --region "$REGION" --internet-gateway-id "$id" --vpc-id "$vpc"
    run aws ec2 delete-internet-gateway --region "$REGION" --internet-gateway-id "$id"
  done
  run aws ec2 delete-vpc --region "$REGION" --vpc-id "$vpc"
  if aws iam get-role --role-name "$ROLE_FLUX" >/dev/null 2>&1; then
    run aws iam delete-role-policy --role-name "$ROLE_FLUX" --policy-name journaux-de-flux
    run aws iam delete-role --role-name "$ROLE_FLUX"
  fi
}
