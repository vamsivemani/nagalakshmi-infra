import base64
import json
import logging
import os

import boto3

logger = logging.getLogger()
logger.setLevel(logging.INFO)

sqs = boto3.client("sqs")

ENTITY_HEADER = os.environ.get("ENTITY_HEADER", "entity").lower()
ACTION_HEADER = os.environ.get("ACTION_HEADER", "action").lower()
CUSTOMER_VALUE = os.environ.get("CUSTOMER_VALUE", "customers").lower()
ORDER_VALUE = os.environ.get("ORDER_VALUE", "orders").lower()
QUEUE_URL = os.environ["QUEUE_URL"]


def handler(event, context):
    headers = {k.lower(): v for k, v in (event.get("headers") or {}).items()}
    entity = (headers.get(ENTITY_HEADER) or "").strip().lower()
    action = (headers.get(ACTION_HEADER) or "").strip()

    if entity not in (CUSTOMER_VALUE, ORDER_VALUE):
        logger.warning("unrecognized or missing %s header: %r", ENTITY_HEADER, entity)
        return {
            "statusCode": 400,
            "body": json.dumps({"error": f"missing or unrecognized {ENTITY_HEADER} header"}),
        }

    body = event.get("body") or ""
    if event.get("isBase64Encoded"):
        body = base64.b64decode(body).decode("utf-8")

    try:
        data = json.loads(body) if body else None
    except json.JSONDecodeError:
        data = body

    envelope = {
        "operation": action,
        "entity": entity,
        "data": data,
    }

    message_attributes = {
        "ZohoEntity": {"DataType": "String", "StringValue": entity},
    }
    if action:
        message_attributes["ZohoAction"] = {"DataType": "String", "StringValue": action}

    sqs.send_message(
        QueueUrl=QUEUE_URL,
        MessageBody=json.dumps(envelope),
        MessageAttributes=message_attributes,
    )

    return {"statusCode": 200, "body": json.dumps({"status": "queued", "entity": entity, "action": action})}
