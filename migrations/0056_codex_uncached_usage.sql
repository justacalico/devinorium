-- Codex reported thread totals that include every cached re-read of the
-- prompt. Those rows were stored as input and total, so a day of tool calls
-- showed tens of millions of tokens. Rewrite them to the uncached input
-- plus output that Codex itself displays, and move the session baseline
-- onto the same scale so the next turn does not treat the drop as a reset.

UPDATE usage_events
SET input_tokens = MAX(0, input_tokens - cached_read_tokens),
    total_tokens = MAX(0, input_tokens - cached_read_tokens) + output_tokens
WHERE provider_id IN (SELECT id FROM provider_instances WHERE driver = 'codex')
   OR provider_id = 'codex';

UPDATE usage_sessions
SET input_tokens = MAX(0, input_tokens - cached_read_tokens),
    total_tokens = MAX(0, input_tokens - cached_read_tokens) + output_tokens
WHERE provider_id IN (SELECT id FROM provider_instances WHERE driver = 'codex')
   OR provider_id = 'codex';
