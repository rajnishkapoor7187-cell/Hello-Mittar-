/*
# Grant owner dashboard read access to the PIN value column

1. Modified privileges
- Adds the `pin` column to the existing column-narrowed SELECT grant on `access_pins` for authenticated users.
- Row Level Security still restricts rows to accounts with the protected `role = owner` JWT claim, so this grant only benefits the owner dashboard, which must display the PIN so it can be sent to the customer.
- No other columns or privileges change.
*/
GRANT SELECT (pin) ON public.access_pins TO authenticated;
