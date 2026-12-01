import modules/plans/application/dto.{
  type CheckFeatureAccessInput, type CheckFeatureAccessOutput,
  CheckFeatureAccessInput,
}
import shared/domain/error.{type AppError}
import shared/infra/http/auth.{type Principal}
import shared/infra/http/request
import wisp.{type Response}

/// Blocks requests from users whose plan does not include a feature. The rule
/// itself lives in the check_feature_access use case. No route of this module
/// uses it; apps add it to their own routes, after `auth.require_principal`:
///
///     use principal <- auth.require_principal(req, ctx.authenticator)
///     use access <- feature_gate.require_feature(ctx.feature_gate, principal, "export")
///
pub type FeatureGate {
  FeatureGate(
    check_access: fn(CheckFeatureAccessInput) ->
      Result(CheckFeatureAccessOutput, AppError),
  )
}

/// Lets through only users whose active subscription grants `feature`, handing
/// `next` the subscription that granted it.
pub fn require_feature(
  gate: FeatureGate,
  principal: Principal,
  feature: String,
  next: fn(CheckFeatureAccessOutput) -> Response,
) -> Response {
  gate.check_access(CheckFeatureAccessInput(
    user_id: principal.user_id,
    feature:,
  ))
  |> request.require(next)
}
