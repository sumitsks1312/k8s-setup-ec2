#!/bin/bash
set -e

#############################################
#               CONFIG VARIABLES
#############################################

KEY_NAME="k8s-key"
SECURITY_GROUP="k8s-cluster-sg"

AMI_ID="ami-0e6a50b0059fd2cc3"
INSTANCE_TYPE="t3.medium"
SUBNET_ID="subnet-0adadd6f0c8a424a1"

MASTER_NAME="k8s-master"
WORKER1_NAME="k8s-worker1"
WORKER2_NAME="k8s-worker2"

#############################################
#          CREATE OR VERIFY KEY PAIR
#############################################

echo "==== Checking Key Pair ===="
if aws ec2 describe-key-pairs --key-names "$KEY_NAME" >/dev/null 2>&1; then
  echo "Key pair '$KEY_NAME' already exists. Skipping creation."
else
  echo "Creating key pair: $KEY_NAME"
  aws ec2 create-key-pair \
    --key-name $KEY_NAME \
    --query 'KeyMaterial' \
    --output text > ${KEY_NAME}.pem

  chmod 400 ${KEY_NAME}.pem
  echo "Key pair created: ${KEY_NAME}.pem"
fi

#############################################
#       CREATE OR REUSE SECURITY GROUP
#############################################

echo "==== Checking Security Group ===="
SG_ID=$(aws ec2 describe-security-groups \
  --group-names "$SECURITY_GROUP" \
  --query 'SecurityGroups[0].GroupId' \
  --output text 2>/dev/null || true)

if [ "$SG_ID" = "None" ] || [ -z "$SG_ID" ]; then
  echo "Security group '$SECURITY_GROUP' does not exist. Creating..."
  SG_ID=$(aws ec2 create-security-group \
    --group-name $SECURITY_GROUP \
    --description "Kubernetes cluster security group" \
    --query 'GroupId' \
    --output text)
  echo "Created Security Group ID: $SG_ID"
else
  echo "Security group '$SECURITY_GROUP' already exists. SG ID: $SG_ID"
fi

#############################################
#      ADD SECURITY GROUP RULES (SAFE)
#############################################

echo "==== Adding Security Group Rules (skipping duplicates) ===="

safe_authorize() {
  aws ec2 authorize-security-group-ingress "$@" 2>/dev/null || \
    echo "Rule already exists or skipped"
}

safe_authorize --group-id $SG_ID --protocol tcp --port 22 --cidr 0.0.0.0/0
safe_authorize --group-id $SG_ID --protocol tcp --port 6443 --source-group $SG_ID
safe_authorize --group-id $SG_ID --protocol tcp --port 2379-2380 --source-group $SG_ID
safe_authorize --group-id $SG_ID --protocol tcp --port 10250 --source-group $SG_ID
safe_authorize --group-id $SG_ID --protocol tcp --port 10257-10259 --source-group $SG_ID
safe_authorize --group-id $SG_ID --protocol tcp --port 30000-32767 --cidr 0.0.0.0/0
safe_authorize --group-id $SG_ID --protocol -1 --port -1 --source-group $SG_ID

#############################################
#      FUNCTION TO GET OR CREATE INSTANCE
#############################################

get_or_create_instance() {
  local NAME=$1
  local INSTANCE_ID

  # Check if instance already exists (running or pending)
  INSTANCE_ID=$(aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=$NAME" "Name=instance-state-name,Values=pending,running" \
    --query "Reservations[0].Instances[0].InstanceId" \
    --output text 2>/dev/null || true)

  if [ -n "$INSTANCE_ID" ] && [ "$INSTANCE_ID" != "None" ]; then
    >&2 echo "Instance '$NAME' already exists. Instance ID: $INSTANCE_ID"
  else
    >&2 echo "Creating instance '$NAME'..."
    INSTANCE_ID=$(aws ec2 run-instances \
      --image-id $AMI_ID \
      --instance-type $INSTANCE_TYPE \
      --key-name $KEY_NAME \
      --security-group-ids $SG_ID \
      --subnet-id $SUBNET_ID \
      --associate-public-ip-address \
      --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$NAME}]" \
      --query 'Instances[0].InstanceId' \
      --output text)
    >&2 echo "Instance created: $INSTANCE_ID"
  fi

  # Wait until the instance is running
  >&2 echo "Waiting for instance '$NAME' to be in 'running' state..."
  aws ec2 wait instance-running --instance-ids $INSTANCE_ID

  # Wait until public IP is assigned
  local IP=""
  until [ -n "$IP" ] && [ "$IP" != "None" ]; do
    IP=$(aws ec2 describe-instances \
      --instance-ids $INSTANCE_ID \
      --query "Reservations[0].Instances[0].PublicIpAddress" \
      --output text)
    [ -n "$IP" ] && [ "$IP" != "None" ] || sleep 2
  done

  >&2 echo "Instance '$NAME' Public IP: $IP"

  # Return only ID and IP for read command
  echo "$INSTANCE_ID $IP"
}

#############################################
#            LAUNCH OR REUSE NODES
#############################################

echo "========================================"
echo "        Launching EC2 Instances         "
echo "========================================"

read MASTER_ID MASTER_IP <<< $(get_or_create_instance $MASTER_NAME)
read WORKER1_ID WORKER1_IP <<< $(get_or_create_instance $WORKER1_NAME)
read WORKER2_ID WORKER2_IP <<< $(get_or_create_instance $WORKER2_NAME)

#############################################
#                OUTPUT SUMMARY
#############################################

echo "========================================"
echo "          K8s Cluster Instances         "
echo "========================================"
echo "Master Node:  $MASTER_ID  | IP: $MASTER_IP"
echo "Worker Node:  $WORKER1_ID | IP: $WORKER1_IP"
echo "Worker Node:  $WORKER2_ID | IP: $WORKER2_IP"
echo "========================================"

echo ""
echo "==== SSH Commands ===="
echo "SSH Master Node:"
echo "ssh -i ${KEY_NAME}.pem ubuntu@${MASTER_IP}"
echo "SSH Worker Node:"
echo "ssh -i ${KEY_NAME}.pem ubuntu@${WORKER1_IP}"
echo "SSH Worker Node:"
echo "ssh -i ${KEY_NAME}.pem ubuntu@${WORKER2_IP}"
echo ""
echo "Setup complete!"
