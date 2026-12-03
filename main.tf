provider "aws" {
    region = "eu-central-1"
}

variable vpc_cidr_block {}
variable subnet_cidr_block {}
variable avail_zone {}
variable env_prefix {}
variable my_ip {}
variable instance_type {}
variable public_key_location {}
variable private_key_location {}

resource "aws_vpc" "myapp-vpc" {
    cidr_block = var.vpc_cidr_block
    tags = {
        Name: "${var.env_prefix}-vpc"
    }
}

resource "aws_subnet" "myapp-subnet-1" {
    vpc_id = aws_vpc.myapp-vpc.id
    cidr_block = var.subnet_cidr_block
    availability_zone = var.avail_zone
    tags = {
        Name: "${var.env_prefix}-subnet-1"
    }
}


/*
create another route table and make changes to it instead of changing 
the default one. Additionally, in defining te route block, we can't define
the local route because it is added automatically
*/
# resource "aws_route_table" "myapp-route-table" {
#     vpc_id = aws_vpc.myapp-vpc.id
#     route {
#         cidr_block = "0.0.0.0/0"
#         gateway_id = aws_internet_gateway.myapp-igw.id
#     }
#     tags = {
#         Name: "${var.env_prefix}-rtb"
#     }
# }

resource "aws_internet_gateway" "myapp-igw" {
    vpc_id = aws_vpc.myapp-vpc.id
    tags = {
        Name: "${var.env_prefix}-igw"
    }
}

#associate subnet with the custom route table created above
# resource "aws_route_table_association" "a-rtb-subnet"{
#     subnet_id = aws_subnet.myapp-subnet-1.id
#     route_table_id = aws_route_table.myapp-route-table.id
# }

resource "aws_default_route_table" "main-rtb" {
    default_route_table_id = aws_vpc.myapp-vpc.default_route_table.id
    route {
        cidr_block = "0.0.0.0/0"
        gateway_id = aws_internet_gateway.myapp-igw.id
    }
    tags = {
        Name: "${var.env_prefix}-main-rtb"
    }
}

resource "aws_security_group" "myapp-sg"{
    name = myapp-sg
    vpc_id = aws_vpc.myapp-vpc.id
/*ingress for incoming traffic and egress for outgoing traffic. Port 22 to allow
SSH into the server and 8080 for web access.    
For the egress parameters 0 is for any port and -1 is for all protocols when 
sending out requests.
*/
    ingress {
        from_port = 22
        to_port = 22
        protocol = "TCP"
        cidr_blocks = [var.my_ip]
    }

    ingress {
        from_port = 80
        to_port = 80
        protocol = "TCP"
        # below line means any ip address can access the server on port 8080
        cidr_blocks = ["0.0.0.0/0"] 
    }

    egress {
        # you don't want to restrict the ports or protocols
        from_port = 0
        to_port = 0
        protocol = "-1"
        cidr_blocks = ["0.0.0.0/0"] 
        prefix_list_ids =[] #allows access to VPC endpoints
    }

    tags = {
        Name: "${var.env_prefix}-sg"
    }
}

data "aws_ami" "latest-amazon-linux-image" {
    most_recent = true #latest version of Amazon Machine Image (AMI)
    owners = ["amazon"] #get from AWS console
    filter {
        name = "name" # specifies which attribute we want to filter on
        values = ["amzn2-ami-kernel-*-x86_64-gp2"]
    }

    #you can have multiple filters:
    filter {
        name = "virtualization-type"
        values = ["hvm"]
    }
}

output "aws_ami_id" {
    value = data.aws_ami.latest-amazon-linux-image.id
}

output "ec2_public_ip" {
    value = aws_instance.myapp-server.public_ip
}
#to ssh into the server you need keys. We will automate it:
resource "aws_key_pair" "ssh-key"{
    key_name =  "server-key"
    #the public key is from your local machine. AWS uses it to create 
    #public-private key pair
    public_key = file(var.public_key_location)      
}
resource "aws_instance" "myapp-server" {
    # ami is actually an id and it is also dynamic since it is updated regularly
    # so get it from AWS dynamically
    ami = data.aws_ami.latest-amazon-linux-image.id
    instance_type = var.instance_type
    /* to ensure that the EC2 instance is launched in the subnet
    that we created in the custom VPC and that it be assigned  
    to the security group that we created in the VPC. Otherwise
    it will be launched in one of the subnets in one of the AZ of the 
    default VPC
    */

    subnet_id = aws_subnet.myapp-subnet-1.id
    vpc_security_group_ids = [aws_security_group.myapp-sg.id]
    availability_zone = var.avail_zone

    # this allows us access from the browser as well as ssh into it
    associate_public_ip_address = true 
    key_name = aws_key_pair.ssh-key.key_name

    #the below commands run as soon as the server is initialized
    user_data = file("entry-script.sh")

   
    # user_data_replace_on_change = true  

    connection {
        type ="ssh"
        host = self.public_ip
        privateKey = file(var.private_key_location)
    }
    
    provisioner "file" {
        source = "entry-script.sh"
        destination = "/home/ec2-user/entry-scrptt-on-ec2.sh"
    }
    #script attribute copies the script to the remote server and also executes it in one command
    provisioner "remote-exec"{
       script = "entry-script.sh"
    }

    provisioner "local-exec" {
        command = "echo ${self.public_ip} > output.txt"
    }
    tags = {
        Name: "${var.env_prefix}-server"
    }
 
}

