import { randomUUID } from "node:crypto";
import pino from "pino";

export function createLogger(config, destination) {
  const lifecycleId = randomUUID();
  return pino(
    {
      level: config.logLevel,
      messageKey: "message",
      base: { service: config.service, version: config.version },
      timestamp: () => ',"timestamp":"' + new Date().toISOString() + '"',
      formatters: { level: (level) => ({ level }) },
      mixin(_obj, _level, logger) {
        return logger.bindings().request_id ? {} : { request_id: lifecycleId };
      },
    },
    destination,
  );
}

export function requestLogging(logger) {
  return (req, res, next) => {
    req.log = logger.child({ request_id: req.id });
    next();
  };
}
