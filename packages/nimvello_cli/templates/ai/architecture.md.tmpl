# Architecture

Use this flow for feature work:

Page -> Controller -> Repository -> Nimvello.api

Rules:
- Pages render UI and call controller methods.
- Controllers coordinate state, validation, navigation, and user feedback.
- Repositories are the only layer that calls `Nimvello.api`. `ApiRepository` covers a REST resource; override or add methods where the API differs.
- Models expose `fromJson` and `toJson` for analyzer-friendly API boundaries.

Add a layer only when it has work to do:
- A service between controller and repository, for business rules that span repositories or that several controllers share.
- A data source under the repository, when the data comes from more than one place, such as the API and a local cache.

`make:module --full` generates both. A module that already has them keeps them.
