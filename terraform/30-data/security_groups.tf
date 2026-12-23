# 데이터 저장소마다 SG를 따로 둬서, 노드가 저장소별로 필요한 포트 하나에만 접근하게 한다
# egress 블록을 쓰지 않으면 Terraform이 AWS 기본 allow-all egress 규칙을 지운다. 데이터 저장소는 먼저 바깥으로 연결할 일이 없다
resource "aws_security_group" "data" {
  for_each = local.data_ports

  name        = "${var.project}-${each.key}"
  description = "${each.key} (${each.value}) from EKS nodes only"
  vpc_id      = local.network.vpc_id

  tags = {
    Name = "${var.project}-${each.key}"
  }
}

# 인바운드는 EKS 노드 SG에서 오는 해당 포트만 허용한다 (CIDR이 아닌 SG 참조라 노드 IP가 바뀌어도 그대로 동작한다)
resource "aws_vpc_security_group_ingress_rule" "from_nodes" {
  for_each = local.data_ports

  security_group_id            = aws_security_group.data[each.key].id
  referenced_security_group_id = local.eks.node_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
  description                  = "EKS nodes"
}
