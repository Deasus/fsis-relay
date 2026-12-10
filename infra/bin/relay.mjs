// fsis-relay: one Lightsail server with a fixed (static) IP address that makes the FSIS Recall API call.
// Owner approved 2026-12-10 ("Yes, build it"): nano plan (about $5 a month), static IP (free while attached),
// SSH from one admin address only. Deployed with the db-deploy profile through the CDK bootstrap in us-east-2:
//
//   AWS_PROFILE=db-deploy npx cdk deploy -c adminCidr=<admin address>/32
//
// The admin address is given at deploy time and never committed. The static IP is its own resource, so it stays
// the same when the server is replaced (for example after a change to the first-boot script).
import { App, Stack, CfnOutput, Tags } from 'aws-cdk-lib';
import * as lightsail from 'aws-cdk-lib/aws-lightsail';
import { readFileSync } from 'node:fs';
import { homedir } from 'node:os';

const app = new App();
const adminCidr = app.node.tryGetContext('adminCidr');
if (!/^\d{1,3}(\.\d{1,3}){3}\/32$/.test(adminCidr || '')) throw new Error('give -c adminCidr=<IPv4>/32');
const adminKey = readFileSync(`${homedir()}/.ssh/fsis_relay_admin.pub`, 'utf8').trim();
if (!adminKey.startsWith('ssh-ed25519 ')) throw new Error('~/.ssh/fsis_relay_admin.pub is not an ed25519 public key');

const read = (p) => readFileSync(new URL(p, import.meta.url), 'utf8');
const script = read('../../relay/fsis-relay.sh');
if (script.includes('RELAY_SCRIPT_END')) throw new Error('the relay script must not contain the heredoc end marker');
const template = read('../../relay/user-data.sh');
for (const t of ['__ADMIN_KEY__', '__RELAY_SCRIPT__']) if (template.split(t).length !== 2) throw new Error(`${t} must appear once`);
const userData = template.replace('__ADMIN_KEY__', () => adminKey).replace('__RELAY_SCRIPT__', () => script.trimEnd());

const stack = new Stack(app, 'FsisRelay', {
  env: { account: process.env.CDK_DEFAULT_ACCOUNT, region: 'us-east-2' },   // the account comes from the profile
  description: 'fsis-relay: one fixed-address server making the USDA FSIS Recall API call for health-feeds',
});
Tags.of(stack).add('project', 'health-feeds');

const server = new lightsail.CfnInstance(stack, 'Server', {
  instanceName: 'fsis-relay',
  availabilityZone: 'us-east-2a',
  blueprintId: 'debian_12',
  bundleId: 'nano_3_0',
  userData,
  networking: { ports: [{ fromPort: 22, toPort: 22, protocol: 'tcp', cidrs: [adminCidr] }] },   // nothing else open
});

const ip = new lightsail.CfnStaticIp(stack, 'FixedIp', { staticIpName: 'fsis-relay-ip', attachedTo: server.instanceName });
ip.addResourceDependency(server);

new CfnOutput(stack, 'FixedIpAddress', { value: ip.attrIpAddress });
