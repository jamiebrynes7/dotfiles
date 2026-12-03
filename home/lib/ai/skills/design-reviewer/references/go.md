# Design review: Go

How each principle in `SKILL.md` tends to show up in plain Go. Use these as patterns to
recognise, not a checklist: each still needs a shape, a cost and an alternative.

## 1. Deep modules

- **An exported surface wider than callers need.** A package exports its store, its
  cache and its helper types so that one caller can reach a single method. Every
  exported identifier is a promise to every importer, and `internal/` packages exist
  to keep it small.

  ```go
  // Callers must know to check the cache, then the store, then fill the cache.
  type Cache struct{ ... }
  type Store struct{ ... }
  func (c *Cache) Get(id string) (*User, bool)
  func (s *Store) Load(ctx context.Context, id string) (*User, error)
  ```

  *Alternative:* one exported `Users.Get(ctx, id)` that owns the lookup order; keep
  `Cache` and `Store` unexported.

- **Interfaces declared by the producer.** A package exports `type Service
  interface{...}` with twenty methods next to its only implementation. Go interfaces
  belong to the consumer: each caller declares the two methods it uses, and the
  producer returns a concrete type.
- **Checks in the handler, not the owner.** An `http.Handler` validates input or checks
  a flag before calling `svc.Do(ctx, req)`; a gRPC handler, a CLI command or a worker
  calls `svc.Do` directly and skips it. Move the check into `Do`.
- **Callers translating first.** Every caller does `shard := shardFor(userID)` and then
  `db.Query(shard, ...)`. *Alternative:* `repo.ForUser(userID)` owns the mapping.
- **Shallow wrappers.** `func (c *Client) GetThing(ctx, id) (*Thing, error) { return
  c.inner.GetThing(ctx, id) }` repeated for every method adds a layer and hides
  nothing.
- **Special cases as boolean parameters.** `Save(ctx, item, true, false)` with
  `skipValidation, dryRun bool` adds modes every implementation must handle. Often a
  separate function, or doing the work in a different order, removes them.

## 2. Types mean something

- **A half-filled struct as a key, filter or position.**

  ```go
  // Only CreatedAt and ID are set; everything else is zero.
  func parseCursor(s string) (Item, error)
  func (r *Repo) List(ctx context.Context, after Item, limit int) ([]Item, error)
  ```

  A fake `Item` can reach code that reads `Item.Owner`. *Alternative:* `type
  itemCursor struct{ CreatedAt time.Time; ID int64 }` with `String()` and
  `parseItemCursor()` beside each other, and a `FuzzItemCursor` that round-trips them.

- **Zero values that mean "unset".** A comment says `// 0 means no limit` or
  `// empty means all regions`. The zero value is then both a real value and a
  sentinel. *Alternative:* a pointer, an `Optional`-style type, or a separate field or
  constructor that makes "no limit" explicit.
- **`iota` values persisted or sent over a wire.**

  ```go
  type Status int
  const (
      StatusPending Status = iota
      StatusActive
      StatusClosed
  )
  // ... row.Status = int(s); json.Marshal(struct{ Status Status }{s})
  ```

  Inserting a constant in the middle renumbers every stored row and every client's
  copy, and `0` silently decodes as `StatusPending`. *Alternative:* explicit values
  (`StatusActive Status = 2`) or a string type, an `UNSPECIFIED`/invalid zero, and
  `MarshalText`/`UnmarshalText` that reject unknown values.

- **`string` and `int64` for distinct ids.** `func Move(userID, orgID string)` lets the
  arguments swap silently. `type UserID string` costs nothing and makes the swap a
  compile error.
- **A struct field nothing reads.** A new column is added to the DB model and the
  repository fills it, but no response type or caller uses it.
- **One fact twice.** `Enabled bool` and `DisabledAt *time.Time` on the same struct;
  `Enabled: true` with a `DisabledAt` is now representable.
- **A value threaded beside a type.** `ctx, user, userTZ` passed together through ten
  functions; `userTZ` belongs on `User`, or on whatever produced `User`.

## 3. Contracts can grow without breaking

- **Returning a scalar.** `func (s *Service) Cancel(ctx, id) (bool, error)`, or an RPC
  returning `google.protobuf.BoolValue`. Adding a reason or a refund amount later
  changes every caller. *Alternative:* `(CancelResult, error)` with a struct, even if
  it has one field today; in proto, a dedicated `CancelResponse` message.
- **Positional parameters that will grow.** `NewClient(addr string, timeout
  time.Duration, retries int)`. The fourth setting breaks every call site.
  *Alternative:* an `Options` struct, or functional options, with production defaults.
- **Test-only exports instead of an options struct.**

  ```go
  // export_test.go
  func NewClientForTest(batch int) *Client { return &Client{batchSize: batch} }

  // client.go
  var flushInterval = 5 * time.Second // overridden in tests
  ```

  Tests now build the client differently from production, and package variables
  overridden in tests break `t.Parallel()`. *Alternative:* `type Options struct{
  BatchSize int; FlushInterval time.Duration }`, a `New(opts Options)` that fills
  zero fields with defaults, and tests that pass their own `Options`.

- **Errors as part of the contract.** Callers match on `err.Error()` strings, or a
  function returns `fmt.Errorf("not found")` that callers test with `strings.Contains`.
  *Alternative:* an exported sentinel (`ErrNotFound`) or error type, wrapped with
  `%w` and checked with `errors.Is`/`errors.As`.
- **Struct tags as a published format.** Renaming a field with no `json:"..."` tag
  renames the wire field. A struct that is serialised needs explicit tags, and a
  review should treat a change to them as a contract change.
- **"The first" of many.** `func (o *Order) Shipment() *Shipment` when an order can
  ship in parts.

## 4. One source of truth, paired logic together

- **Encode and decode in different files or packages.** `fmt.Sprintf("%s/%d", a, b)` in
  a writer and `strings.SplitN(s, "/", 2)` plus `strconv.Atoi` in a reader. Put both on
  one type, side by side, and fuzz the round trip.
- **Open without a paired close.** A constructor starts a goroutine or opens a file
  and the caller must remember a separate `Stop()`. Return a `Close() error` from the
  same type, and say who calls it.
- **Defaults declared twice.** A default in a flag definition, another in the config
  struct's constructor, and a third in a `if x == 0 { x = ... }` deep in the code.
  Keep one, in the options-filling function.
- **Re-deriving owned state.** A handler recomputes a status from timestamps that a
  domain method (`order.Status()`) already computes.
