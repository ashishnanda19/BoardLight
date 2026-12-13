-- Safe to run on every start: everything here is "if not exists".
create table if not exists users (
    id uuid primary key default gen_random_uuid(),
    email text not null unique,
    created_at timestamptz not null default now()
);

-- What the person calls themselves; shown on their classes and notes.
alter table users add column if not exists name text not null default '';

create table if not exists login_links (
    token_hash text primary key,
    email text not null,
    device_id uuid not null,
    created_at timestamptz not null default now(),
    expires_at timestamptz not null,
    used_at timestamptz
);
alter table login_links add column if not exists name text not null default '';

create table if not exists devices (
    user_id uuid not null references users,
    id uuid not null,
    name text not null,
    activated_at timestamptz not null default now(),
    deactivated_at timestamptz,
    primary key (user_id, id)
);

create table if not exists sessions (
    token_hash text primary key,
    user_id uuid not null references users,
    device_id uuid not null,
    created_at timestamptz not null default now(),
    expires_at timestamptz not null
);

-- The one-time Creator licence.
create table if not exists licenses (
    id bigserial primary key,
    user_id uuid not null references users,
    provider text not null,
    provider_ref text not null,
    status text not null default 'active',
    created_at timestamptz not null default now(),
    unique (provider, provider_ref)
);

create table if not exists subscriptions (
    id bigserial primary key,
    user_id uuid not null references users,
    plan text not null,
    period text not null,
    provider text not null,
    provider_sub_id text not null,
    provider_customer_id text,
    status text not null default 'active',
    anchor_at timestamptz not null,
    paid_until timestamptz not null,
    cancel_at_period_end boolean not null default false,
    created_at timestamptz not null default now(),
    unique (provider, provider_sub_id)
);

-- Teachers who share an Institute subscription.
create table if not exists members (
    owner_id uuid not null references users,
    email text not null,
    created_at timestamptz not null default now(),
    primary key (owner_id, email)
);

create table if not exists ai_jobs (
    id bigserial primary key,
    user_id uuid not null references users,
    account_id uuid not null references users,
    device_id uuid not null,
    lecture_id uuid not null,
    kind text not null,
    status text not null default 'running',
    units int not null,
    plan text not null,
    seconds double precision not null,
    input_tokens bigint not null default 0,
    output_tokens bigint not null default 0,
    cost_usd numeric(14, 6) not null default 0,
    created_at timestamptz not null default now()
);
create index if not exists ai_jobs_lecture on ai_jobs (account_id, lecture_id);
create index if not exists ai_jobs_day on ai_jobs (created_at);

-- Every grant and every spend is a row; there is no stored balance. A spend or a
-- revocation points at the grant it takes from.
create table if not exists credit_ledger (
    id bigserial primary key,
    user_id uuid not null references users,
    delta int not null,
    source text not null,
    grant_id bigint references credit_ledger,
    job_id bigint references ai_jobs,
    device_id uuid,
    key text unique,
    expires_at timestamptz,
    created_at timestamptz not null default now()
);
create index if not exists credit_ledger_user on credit_ledger (user_id);

create table if not exists payments (
    id bigserial primary key,
    user_id uuid not null references users,
    provider text not null,
    provider_ref text not null,
    sku text not null,
    amount_minor bigint not null,
    currency text not null,
    refunded_at timestamptz,
    created_at timestamptz not null default now(),
    unique (provider, provider_ref)
);

create table if not exists webhook_events (
    provider text not null,
    event_id text not null,
    type text not null,
    created_at timestamptz not null default now(),
    primary key (provider, event_id)
);

create table if not exists price_config (
    version int primary key,
    body jsonb not null,
    created_at timestamptz not null default now()
);

-- One row per day the spending cap alert was sent.
create table if not exists alerts (
    day date primary key
);
