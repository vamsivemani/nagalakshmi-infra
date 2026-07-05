import json
import logging

logger = logging.getLogger()
logger.setLevel(logging.INFO)


def handler(event, context):
    for record in event.get("Records", []):
        try:
            envelope = json.loads(record.get("body") or "{}")
        except json.JSONDecodeError:
            logger.warning("non-JSON SQS message body: %r", record.get("body"))
            continue

        logger.info(
            "zoho-sync-pull received operation=%s entity=%s",
            envelope.get("operation"),
            envelope.get("entity"),
        )
        logger.info("payload:\n%s", json.dumps(envelope.get("data"), indent=2, default=str))
