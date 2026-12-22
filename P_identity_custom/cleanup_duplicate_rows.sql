-- Optional. Deletes the extra rows that the old identity script inserted
-- (identifier "license:...", "steam:...", etc). ESX always gives its own rows
-- an ssn and accounts; these have neither.
--
-- Run it only AFTER every affected player has joined once with the fixed
-- resources: that join copies their name and skin onto their real ESX row.

-- Run this first to see which rows will be removed:
SELECT identifier, firstname, lastname FROM users
WHERE identifier REGEXP '^(license2?|steam|fivem|ip):' AND (ssn IS NULL OR ssn = '') AND accounts IS NULL;

DELETE FROM users
WHERE identifier REGEXP '^(license2?|steam|fivem|ip):' AND (ssn IS NULL OR ssn = '') AND accounts IS NULL;
