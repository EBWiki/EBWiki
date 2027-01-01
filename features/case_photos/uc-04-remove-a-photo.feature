@UC-04
Feature: UC-04 An editor removes a case photo
  An editor can take a photo down. The case page then shows the placeholder
  picture.

  Background:
    Given I am signed in as an editor
    And a case exists

  Scenario: The current photo is removed
    Given the case already has the photo "portrait_400x500.png"
    When I remove the case's photo
    Then I see "Case was updated!"
    And the case has no photo
