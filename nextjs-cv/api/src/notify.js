const { SQSClient, SendMessageCommand, GetQueueUrlCommand } = require("@aws-sdk/client-sqs");

// The contact is already persisted. A notification failure must not trigger a duplicate POST.
async function notify(id) {
  const endpoint = process.env.FLOCI_ENDPOINT;
  if (!endpoint) return;
  if (!["http://floci:4566", "http://127.0.0.1:4566"].includes(endpoint)) {
    throw new Error("Local Floci endpoint required");
  }
  const sqs = new SQSClient({
    region: "us-east-1", endpoint, useQueueUrlAsEndpoint: false, maxAttempts: 1,
    credentials: { accessKeyId: "test", secretAccessKey: "test" },
  });
  const options = { abortSignal: AbortSignal.timeout(3000) };
  try {
    const { QueueUrl } = await sqs.send(new GetQueueUrlCommand({ QueueName: "contact" }), options);
    await sqs.send(new SendMessageCommand({
      QueueUrl, MessageBody: JSON.stringify({ event: "contact.saved", id }),
    }), options);
  } finally {
    sqs.destroy();
  }
}

module.exports = notify;
