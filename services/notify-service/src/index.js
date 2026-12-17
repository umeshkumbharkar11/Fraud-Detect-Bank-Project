'use strict';

/**
 * FraudShield notify-service (Tier 2) — Step 5: Customer Awareness.
 * POST /notify { channel: "sms"|"email", to, subject, message }
 *
 * In AWS: SMS via Amazon SNS, email via Amazon SES (IAM role credentials,
 * no keys in code). Locally (no AWS env): logs the message so the full
 * flow is testable with docker compose.
 */

const express = require('express');

const app = express();
app.use(express.json({ limit: '32kb' }));
app.disable('x-powered-by');

const PORT = Number(process.env.PORT || 3001);
const AWS_REGION = process.env.AWS_REGION || 'ap-south-1';
const SNS_TOPIC_ARN = process.env.SNS_TOPIC_ARN || ''; // fraud-team alerts topic
const SES_FROM = process.env.SES_FROM_EMAIL || ''; // verified SES sender
const AWS_ENABLED = process.env.AWS_ENABLED === 'true';

let snsClient = null;
let sesClient = null;
if (AWS_ENABLED) {
  // Lazy-require so local runs without AWS SDK config still work.
  const { SNSClient } = require('@aws-sdk/client-sns');
  const { SESClient } = require('@aws-sdk/client-ses');
  snsClient = new SNSClient({ region: AWS_REGION });
  sesClient = new SESClient({ region: AWS_REGION });
}

async function sendSms(to, message) {
  if (!AWS_ENABLED) {
    console.log(`[notify:local] SMS -> ${to}: ${message}`);
    return { delivered: false, mode: 'local-log' };
  }
  const { PublishCommand } = require('@aws-sdk/client-sns');
  // Direct SMS to a phone number (E.164). India: prefix +91.
  const phone = to.startsWith('+') ? to : `+91${to}`;
  const out = await snsClient.send(
    new PublishCommand({ PhoneNumber: phone, Message: message })
  );
  return { delivered: true, mode: 'sns', messageId: out.MessageId };
}

async function sendEmail(to, subject, message) {
  if (!AWS_ENABLED) {
    console.log(`[notify:local] EMAIL -> ${to} | ${subject} | ${message}`);
    return { delivered: false, mode: 'local-log' };
  }
  if (SNS_TOPIC_ARN && to === (process.env.FRAUD_TEAM_EMAIL || '')) {
    // Fraud-team alerts go to the SNS topic (email/Slack subscribers).
    const { PublishCommand } = require('@aws-sdk/client-sns');
    const out = await snsClient.send(
      new PublishCommand({ TopicArn: SNS_TOPIC_ARN, Subject: subject.slice(0, 100), Message: message })
    );
    return { delivered: true, mode: 'sns-topic', messageId: out.MessageId };
  }
  const { SendEmailCommand } = require('@aws-sdk/client-ses');
  const out = await sesClient.send(
    new SendEmailCommand({
      Source: SES_FROM,
      Destination: { ToAddresses: [to] },
      Message: {
        Subject: { Data: subject },
        Body: { Text: { Data: message } },
      },
    })
  );
  return { delivered: true, mode: 'ses', messageId: out.MessageId };
}

app.post('/notify', async (req, res) => {
  const { channel, to, subject = 'FraudShield update', message } = req.body || {};
  if (!channel || !to || !message) {
    return res.status(400).json({ error: 'channel, to and message are required' });
  }
  try {
    const result =
      channel === 'sms' ? await sendSms(to, message) : await sendEmail(to, subject, message);
    return res.json({ ok: true, ...result });
  } catch (err) {
    console.error('notify failed:', err);
    return res.status(502).json({ ok: false, error: 'Notification delivery failed' });
  }
});

app.get('/health', (req, res) =>
  res.json({ status: 'ok', service: 'notify-service', awsEnabled: AWS_ENABLED })
);

app.use((req, res) => res.status(404).json({ error: 'Not found' }));

if (require.main === module) {
  app.listen(PORT, () => console.log(`notify-service listening on :${PORT} (aws=${AWS_ENABLED})`));
}

module.exports = app;
