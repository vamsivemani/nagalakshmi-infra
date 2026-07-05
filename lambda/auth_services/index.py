import json
import logging

logger = logging.getLogger()
logger.setLevel(logging.INFO)


def handler(event, context):
    logger.info("auth-services invoked: %s", json.dumps(event, default=str))
    return {"statusCode": 200, "body": json.dumps({"status": "ok", "service": "auth-services"})}
