-- FIX CREATE Team DevKarimi

SELECT identifier, firstname, lastname FROM users
WHERE identifier REGEXP '^(license2?|steam|fivem|ip):' AND (ssn IS NULL OR ssn = '') AND accounts IS NULL;

DELETE FROM users
WHERE identifier REGEXP '^(license2?|steam|fivem|ip):' AND (ssn IS NULL OR ssn = '') AND accounts IS NULL;
