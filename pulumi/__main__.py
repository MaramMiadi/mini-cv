import pulumi_aws as aws
import pulumi
provider = aws.Provider("local", region="us-east-1", access_key="test", secret_key="test",
    skip_credentials_validation=True, skip_metadata_api_check=True, skip_requesting_account_id=True,
    endpoints=[aws.ProviderEndpointArgs(sqs="http://127.0.0.1:4566")])
aws.sqs.Queue("demo", name="pulumi-demo", opts=pulumi.ResourceOptions(provider=provider))
